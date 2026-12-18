# frozen_string_literal: true

require_relative "../../lib/helper"
require_relative "fake_server"

# This file is for directly testing both implicit TLS connection and the
# STARTTLS command.
#
# Note that, although the default for test connections is plain-text, some other
# test files also use TLS connections when the TLS state affects the behavior
# of the methods being tested.
class IMAP_TLS_Test < Net::IMAP::TestCase
  CA_FILE = File.expand_path("../fixtures/cacert.pem", __dir__)
  SERVER_KEY = File.expand_path("../fixtures/server.key", __dir__)
  SERVER_CERT = File.expand_path("../fixtures/server.crt", __dir__)

  include Net::IMAP::TestCase::SimpleTCPServerHelper
  include Net::IMAP::FakeServer::TestHelper

  if defined?(OpenSSL)
    def test_imaps_unknown_ca
      assert_local_raise(OpenSSL::SSL::SSLError) do
        imaps_test do |port|
          begin
            Net::IMAP.new("localhost",
                          :port => port,
                          :ssl => true)
          rescue SystemCallError
            skip $!
          end
        end
      end
    end

    def assert_tls_unstarted(imap)  = assert_tls_stage imap, :unstarted
    def assert_tls_incomplete(imap) = assert_tls_stage imap, :incomplete
    def assert_tls_unverified(imap) = assert_tls_stage imap, :unverified
    def assert_tls_verified(imap)   = assert_tls_stage imap, :verified

    STAGES = %i[unstarted incomplete unverified verified].freeze

    INSPECT_INCLUDES = {
      unstarted:  " PLAINTEXT (TLS NOT STARTED) disconnected",
      incomplete: " TLS (NOT ESTABLISHED) disconnected",
      unverified: " TLS (NOT VERIFIED) disconnected",
      verified:   " TLS disconnected",
    }

    def assert_tls_stage(imap, stage)
      socket, connected, verified = Array.new(3) { _1 < STAGES.index(stage) }
      assert imap.ssl_ctx_params.frozen?, "#ssl_ctx_params should be frozen"
      assert_kind_of Hash, imap.ssl_ctx_params,
                     "#ssl_ctx_params should be a Hash"
      assert_kind_of OpenSSL::SSL::SSLContext, imap.ssl_ctx,
                     "#ssl_ctx should be an OpenSSL::SSL::SSLContext"
      assert_equal socket, imap.tls_socket?,
                   "#tls_socket? should be #{socket}"
      assert_equal connected, imap.tls_connected?,
                   "#tls_connected? should be #{connected}"
      assert_equal verified, imap.tls_verified?,
                   "#tls_verified? should be #{verified}"
      assert_include imap.inspect, INSPECT_INCLUDES.fetch(stage)
    end

    def test_imaps_with_ca_file
      # Assert verified *after* the imaps_test and assert_nothing_raised blocks.
      # Otherwise, failures can't logout and need to wait for the timeout.
      verified, imap = :unknown, nil
      ssl_ctx_params = { ca_file: CA_FILE }
      assert_nothing_raised do
        begin
          imaps_test do |port|
            imap = Net::IMAP.new("localhost",
                                port: port,
                                ssl: ssl_ctx_params)
            verified = imap.tls_verified?
            imap
          rescue SystemCallError
            skip $!
          end
        rescue OpenSSL::SSL::SSLError => e
          raise e unless /darwin/ =~ RUBY_PLATFORM
        end
      end
      assert_equal true, verified
      assert_tls_verified imap
      assert_equal ssl_ctx_params, imap.ssl_ctx_params
      refute_same  ssl_ctx_params, imap.ssl_ctx_params
      refute ssl_ctx_params.frozen?
      assert_equal(CA_FILE, imap.ssl_ctx.ca_file)
      assert_equal(OpenSSL::SSL::VERIFY_PEER, imap.ssl_ctx.verify_mode)
      assert imap.ssl_ctx.verify_hostname
    end

    def test_imaps_verify_none
      # Assert verified *after* the imaps_test and assert_nothing_raised blocks.
      # Otherwise, failures can't logout and need to wait for the timeout.
      verified, imap = :unknown, nil
      assert_nothing_raised do
        begin
          imaps_test do |port|
            imap = Net::IMAP.new(
              server_addr,
              port: port,
              ssl: { :verify_mode => OpenSSL::SSL::VERIFY_NONE }
            )
            verified = imap.tls_verified?
            imap
          end
        rescue OpenSSL::SSL::SSLError => e
          raise e unless /darwin/ =~ RUBY_PLATFORM
        end
      end
      assert_equal false, verified
      assert_tls_unverified imap
      assert_equal({verify_mode: OpenSSL::SSL::VERIFY_NONE},
                   imap.ssl_ctx_params)
      assert_equal(nil, imap.ssl_ctx.ca_file)
      assert_equal(OpenSSL::SSL::VERIFY_NONE, imap.ssl_ctx.verify_mode)
    end

    def test_imaps_post_connection_check
      assert_local_raise(OpenSSL::SSL::SSLError) do
        imaps_test do |port|
          # server_addr is different from the hostname in the certificate,
          # so the following code should raise a SSLError.
          Net::IMAP.new(server_addr,
                        :port => port,
                        :ssl => { :ca_file => CA_FILE })
        end
      end
    end

    def test_starttls_unknown_ca
      omit "This test is not working with Windows" if RUBY_PLATFORM =~ /mswin|mingw/

      imap = nil
      ex = nil
      starttls_test do |port|
        imap = Net::IMAP.new("localhost", port: port)
        begin
          imap.starttls
        rescue => ex
        end
        imap
      end
      assert_kind_of(OpenSSL::SSL::SSLError, ex)
      assert_local_backtrace ex
      assert_tls_incomplete imap
      assert_equal({}, imap.ssl_ctx_params)
      assert_equal(nil, imap.ssl_ctx.ca_file)
      assert_equal(OpenSSL::SSL::VERIFY_PEER, imap.ssl_ctx.verify_mode)
    end

    def test_starttls
      initial_verified, initial_ctx, initial_params = :unknown, :unknown, :unknown
      imap = nil
      starttls_test do |port|
        imap = Net::IMAP.new("localhost", :port => port)
        initial_verified = imap.tls_verified?
        initial_params   = imap.ssl_ctx_params
        initial_ctx      = imap.ssl_ctx
        imap.starttls(:ca_file => CA_FILE)
        imap
      end
      assert_equal false, initial_verified
      assert_equal false, initial_params
      assert_equal nil,   initial_ctx
      assert_tls_verified imap
      assert_equal({ca_file: CA_FILE}, imap.ssl_ctx_params)
    rescue SystemCallError
      skip $!
    ensure
      if imap && !imap.disconnected?
        imap.disconnect
      end
    end

    def test_starttls_stripping_not_ok
      imap = nil
      server = create_tcp_server
      port = server.addr[1]
      start_server do
        sock = server.accept
        begin
          sock.print("* OK test server\r\n")
          sock.gets
          sock.print("RUBY0001 BUG unhandled command\r\n")
        ensure
          sock.close
          server.close
        end
      end
      begin
        imap = Net::IMAP.new("localhost", :port => port)
        assert_reraised(Net::IMAP::InvalidResponseError, imap:) do
          imap.starttls(:ca_file => CA_FILE)
        end
        assert imap.disconnected?
      ensure
        imap.disconnect if imap && !imap.disconnected?
      end

      assert_tls_unstarted imap
      assert_equal({ca_file: CA_FILE},        imap.ssl_ctx_params)
      assert_equal(CA_FILE,                   imap.ssl_ctx.ca_file)
      assert_equal(OpenSSL::SSL::VERIFY_PEER, imap.ssl_ctx.verify_mode)
    end

    def test_starttls_stripping_ok_sent_before_response
      # to coordinate between threads (better than sleep)
      server_to_client, client_to_server = Queue.new, Queue.new
      rcvr_to_client = Queue.new
      imap = nil
      server = create_tcp_server
      port = server.addr[1]
      start_server do
        sock = server.accept
        begin
          sock.print("* OK test server\r\n")
          assert_equal :send_malicious_response, client_to_server.pop
          sock.print("RUBY0001 OK hahaha, fooled you!\r\n")
          server_to_client << :malicious_response_sent
          sock.gets
        ensure
          sock.close
          server.close
        end
      end
      timeout = 5
      timeout *= EnvUtil.timeout_scale || 1 if defined?(EnvUtil.timeout_scale)
      begin
        Timeout.timeout(timeout) do
          imap = Net::IMAP.new("localhost", :port => port)
          imap.add_response_handler do |resp| rcvr_to_client << resp end
          client_to_server << :send_malicious_response
          assert_equal :malicious_response_sent, server_to_client.pop
          # Wait until the receive thread has parsed the injected response and
          # stored it in @tagged_responses, so finish_sending_command can see it.
          # (handle_response stores the tagged response before calling handlers.)
          rcvr_to_client.pop
          assert_local_raise(Net::IMAP::InvalidTaggedResponseError) do
            imap.starttls(:ca_file => CA_FILE)
          end
          assert imap.disconnected?
        end
      ensure
        imap.disconnect if imap && !imap.disconnected?
      end
      assert_tls_unstarted imap
      assert_equal({ca_file: CA_FILE},        imap.ssl_ctx_params)
      assert_equal(CA_FILE,                   imap.ssl_ctx.ca_file)
      assert_equal(OpenSSL::SSL::VERIFY_PEER, imap.ssl_ctx.verify_mode)
    end

  end

  def test_imaps_post_quantum_cryptography
    assert_pqc_connection(implicit_tls: true)
  end

  def test_starttls_post_quantum_cryptography
    assert_pqc_connection(implicit_tls: false)
  end

  private

  def imaps_test(timeout: 10)
    Timeout.timeout(timeout) do
      server = create_tcp_server
      port = server.addr[1]
      ctx = OpenSSL::SSL::SSLContext.new
      ctx.ca_file = CA_FILE
      ctx.key = File.open(SERVER_KEY) { |f|
        OpenSSL::PKey::RSA.new(f)
      }
      ctx.cert = File.open(SERVER_CERT) { |f|
        OpenSSL::X509::Certificate.new(f)
      }
      ssl_server = OpenSSL::SSL::SSLServer.new(server, ctx)
      started = false
      ths = Thread.start do
        Thread.current.report_on_exception = false # always join-ed
        begin
          started = true
          sock = ssl_server.accept
          begin
            sock.print("* OK test server\r\n")
            sock.gets
            sock.print("* BYE terminating connection\r\n")
            sock.print("RUBY0001 OK LOGOUT completed\r\n")
          ensure
            sock.close
          end
        rescue Errno::EPIPE, Errno::ECONNRESET, Errno::ECONNABORTED
        rescue OpenSSL::SSL::SSLError
        end
      end
      sleep 0.001 until started
      begin
        begin
          imap = yield(port)
          imap.logout
          imap
        ensure
          imap.disconnect if imap
        end
      ensure
        ssl_server.close
        ths.join
      end
    end
  end

  def starttls_test
    server = create_tcp_server
    port = server.addr[1]
    start_server do
      sock = server.accept
      begin
        sock.print("* OK test server\r\n")
        sock.gets
        sock.print("RUBY0001 OK completed\r\n")
        ctx = OpenSSL::SSL::SSLContext.new
        ctx.ca_file = CA_FILE
        ctx.key = File.open(SERVER_KEY) { |f|
          OpenSSL::PKey::RSA.new(f)
        }
        ctx.cert = File.open(SERVER_CERT) { |f|
          OpenSSL::X509::Certificate.new(f)
        }
        sock = OpenSSL::SSL::SSLSocket.new(sock, ctx)
        sock.sync_close = true
        sock.accept
        sock.gets
        sock.print("* BYE terminating connection\r\n")
        sock.print("RUBY0002 OK LOGOUT completed\r\n")
      rescue OpenSSL::SSL::SSLError
      ensure
        sock.close
        server.close
      end
    end
    begin
      imap = yield(port)
      imap.logout if !imap.disconnected?
    ensure
      imap.disconnect if imap && !imap.disconnected?
    end
  end

  def assert_pqc_connection(implicit_tls:)
    context, cert_store = pqc_server_context
    params = {cert_store:, verify_mode: OpenSSL::SSL::VERIFY_PEER,
              verify_hostname: true}
    check_pqc_handshake(context, params)
    run_fake_server_in_thread(preauth: false, implicit_tls:,
                              tls: { context: }) do |server|
      ssl  = implicit_tls && params
      client = with_client("localhost", port: server.port, ssl:) do |imap|
        imap.starttls(**params) unless implicit_tls
        assert imap.tls_verified?
        assert_equal "OK",             imap.noop.name
        socket = server.state.tls_socket
        assert_equal "TLSv1.3",        socket.ssl_version
        assert_equal "X25519MLKEM768", socket.group
        assert_equal "mldsa65",        socket.sigalg
        imap
      end
      assert_tls_verified client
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
end
