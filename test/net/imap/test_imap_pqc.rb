# frozen_string_literal: true

require_relative "../../lib/helper"
require_relative "fake_server"

class IMAP_PQC_Test < Net::IMAP::TestCase
  include Net::IMAP::FakeServer::TestHelper

  def test_imaps_pqc
    assert_pqc_connection(implicit_tls: true)
  end

  def test_starttls_pqc
    assert_pqc_connection(implicit_tls: false)
  end

  private

  def assert_pqc_connection(implicit_tls:)
    ctx, store = pqc_server_context
    params = {cert_store: store, verify_mode: OpenSSL::SSL::VERIFY_PEER,
              verify_hostname: true}
    check_pqc_handshake(ctx, params)
    run_fake_server_in_thread(preauth: false, implicit_tls: implicit_tls,
                              tls: {context: ctx}) do |server|
      with_client("localhost", port: server.port, ssl: implicit_tls && params) do |imap|
        imap.starttls(**params) unless implicit_tls
        assert imap.tls_verified?
        assert_equal "OK", imap.noop.name
        socket = server.state.tls_socket
        assert_equal "TLSv1.3", socket.ssl_version
        assert_equal "X25519MLKEM768", socket.group
        assert_equal "mldsa65", socket.sigalg
      end
    end
  end

  # The system crypto policy may exclude PQC from the default client offer.
  # Probe OpenSSL separately so that IMAP handshake errors always fail the test.
  def check_pqc_handshake(ctx, params)
    client_ctx = OpenSSL::SSL::SSLContext.new
    client_ctx.set_params(params)
    Timeout.timeout(5) do
      TCPServer.open("127.0.0.1", 0) do |tcp|
        server = Thread.new do
          Thread.current.report_on_exception = false
          peer = OpenSSL::SSL::SSLServer.new(tcp, ctx).accept
          peer.write "OK"
        ensure
          peer&.close
        end
        TCPSocket.open("127.0.0.1", tcp.addr[1]) do |socket|
          ssl = OpenSSL::SSL::SSLSocket.new(socket, client_ctx)
          ssl.hostname = "localhost"
          ssl.connect
          assert_equal "OK", ssl.read(2)
          server.value
        ensure
          ssl&.close
        end
      ensure
        server.kill.join(1) if server && !server.join(1)
      end
    end
  rescue OpenSSL::SSL::SSLError => e
    raise unless /no (suitable|shared) (key share|signature algorithm|cipher)/i.match?(e.message)
    omit "OpenSSL cannot negotiate ML-KEM and ML-DSA: #{e.message}"
  end

  def pqc_server_context
    ctx = OpenSSL::SSL::SSLContext.new
    unless ctx.respond_to?(:groups=) && ctx.respond_to?(:sigalgs=) &&
           OpenSSL::SSL::SSLSocket.method_defined?(:group) &&
           OpenSSL::SSL::SSLSocket.method_defined?(:sigalg)
      omit "OpenSSL lacks TLS group or signature algorithm support"
    end
    begin
      ctx.groups = "X25519MLKEM768"
      ctx.sigalgs = "mldsa65"
      ca_key = OpenSSL::PKey.generate_key("ML-DSA-65")
    rescue OpenSSL::OpenSSLError => e
      omit "ML-KEM or ML-DSA unavailable: #{e.message}"
    end
    ca = pqc_certificate(1, "IMAP Test CA", ca_key, nil, ca_key)
    store = OpenSSL::X509::Store.new
    store.add_cert(ca)
    ctx.key = OpenSSL::PKey.generate_key("ML-DSA-65")
    ctx.cert = pqc_certificate(2, "localhost", ctx.key, ca, ca_key)
    [ctx, store]
  end

  def pqc_certificate(serial, name, key, issuer, signing_key)
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = serial
    cert.subject = OpenSSL::X509::Name.parse("/CN=#{name}")
    cert.issuer = issuer ? issuer.subject : cert.subject
    cert.public_key = key
    cert.not_before = Time.now - 60
    cert.not_after = Time.now + 3600
    ef = OpenSSL::X509::ExtensionFactory.new(issuer || cert, cert)
    if issuer
      cert.add_extension(ef.create_extension("subjectAltName", "DNS:#{name}"))
    else
      cert.add_extension(ef.create_extension("basicConstraints", "CA:TRUE", true))
      cert.add_extension(ef.create_extension("keyUsage", "keyCertSign", true))
    end
    cert.sign(signing_key, nil)
    cert
  end
end if defined?(OpenSSL::SSL)
