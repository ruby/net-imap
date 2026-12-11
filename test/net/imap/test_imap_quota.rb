# frozen_string_literal: true

require "net/imap"
require "test/unit"
require_relative "fake_server"

class IMAPQuotaTest < Net::IMAP::TestCase
  include Net::IMAP::FakeServer::TestHelper

  test "#setquota(quota_root, limit)" do
    with_fake_server do |server, imap|
      server.on "SETQUOTA", &:done_ok

      # QuotaData arg
      quota = Net::IMAP::QuotaData.new("root")
      imap.setquota quota, {}
      rcvd_cmd = server.commands.pop
      assert_equal "SETQUOTA", rcvd_cmd.name
      assert_equal "root ()",  rcvd_cmd.args
      imap.setquota quota, storage: 1234
      rcvd_cmd = server.commands.pop
      assert_equal "SETQUOTA", rcvd_cmd.name
      assert_equal "root (STORAGE 1234)",  rcvd_cmd.args

      quota = Net::IMAP::QuotaData.new(
        "root", [
          Net::IMAP::QuotaData::Resource.new("MESSAGE", 9999, 2**30),
          Net::IMAP::QuotaData::Resource.new("MAILBOX",    9, 2**10),
        ]
      )
      imap.setquota quota, {}
      rcvd_cmd = server.commands.pop
      assert_equal "SETQUOTA", rcvd_cmd.name
      assert_equal "root (MESSAGE 1073741824 MAILBOX 1024)",
                   rcvd_cmd.args
      imap.setquota quota, "Storage" => 1_234_567_890, "MailBox": nil
      rcvd_cmd = server.commands.pop
      assert_equal "SETQUOTA", rcvd_cmd.name
      assert_equal "root (MESSAGE 1073741824 STORAGE 1234567890)",
                   rcvd_cmd.args

      # resources with "_" chars
      imap.setquota quota, message: nil, annotation_storage: 2**13, "X_Y-Z" => 5
      rcvd_cmd = server.commands.pop
      assert_equal "SETQUOTA", rcvd_cmd.name
      assert_equal "root (MAILBOX 1024 ANNOTATION-STORAGE 8192 X_Y-Z 5)",
                   rcvd_cmd.args

      quota = Net::IMAP::QuotaData.new(
        "root", [
          Net::IMAP::QuotaData::Resource.new("X_Y-Z", 0, 12345)
        ]
      )
      imap.setquota quota, "x_y-z" => 100
      rcvd_cmd = server.commands.pop
      assert_equal "SETQUOTA", rcvd_cmd.name
      assert_equal "root (X_Y-Z 100)", rcvd_cmd.args
      imap.setquota quota, x_y_z: 100
      rcvd_cmd = server.commands.pop
      assert_equal "SETQUOTA", rcvd_cmd.name
      assert_equal "root (X_Y-Z 12345 X-Y-Z 100)", rcvd_cmd.args

      # integer arg
      imap.setquota "INBOX", 512
      rcvd_cmd = server.commands.pop
      assert_equal "SETQUOTA",            rcvd_cmd.name
      assert_equal "INBOX (STORAGE 512)", rcvd_cmd.args

      # string arg
      imap.setquota "INBOX", "512"
      rcvd_cmd = server.commands.pop
      assert_equal "SETQUOTA",            rcvd_cmd.name
      assert_equal "INBOX (STORAGE 512)", rcvd_cmd.args

      # empty quota root, null limit
      imap.setquota "", nil
      rcvd_cmd = server.commands.pop
      assert_equal "SETQUOTA",            rcvd_cmd.name
      assert_equal '"" ()',               rcvd_cmd.args

      # flat array of [resource, limit, ...]
      imap.setquota "#user/alice", %w[foobars 1000 storage 1024 mailbox 10]
      rcvd_cmd = server.commands.pop
      assert_equal "SETQUOTA", rcvd_cmd.name
      assert_equal "#user/alice (FOOBARS 1000 STORAGE 1024 MAILBOX 10)",
                   rcvd_cmd.args

      # nested array of [[resource, limit], ...]
      imap.setquota "#user/alice", [[:storage, 8192], [:message, "1024"]]
      rcvd_cmd = server.commands.pop
      assert_equal "SETQUOTA", rcvd_cmd.name
      assert_equal "#user/alice (STORAGE 8192 MESSAGE 1024)", rcvd_cmd.args

      # hash of { resource => limit, ... }
      imap.setquota "#user/alice", {foo: 123, bar: 567}
      rcvd_cmd = server.commands.pop
      assert_equal "SETQUOTA", rcvd_cmd.name
      assert_equal "#user/alice (FOO 123 BAR 567)",
                   rcvd_cmd.args

      # kwargs of resource: limit, ...
      imap.setquota "#user/alice", annotation_storage: 9999, "message" => "999"
      rcvd_cmd = server.commands.pop
      assert_equal "SETQUOTA", rcvd_cmd.name
      assert_equal "#user/alice (ANNOTATION-STORAGE 9999 MESSAGE 999)",
                   rcvd_cmd.args

      # excludes nils (only in hash or kwarg forms)
      imap.setquota "#user/alice", annotation_storage: 9999, message: nil
      rcvd_cmd = server.commands.pop
      assert_equal "SETQUOTA", rcvd_cmd.name
      assert_equal "#user/alice (ANNOTATION-STORAGE 9999)",
                   rcvd_cmd.args

      # Various argument errors
      assert_implicit_str_type_error do
        imap.setquota nil, 1234
      end

      assert_raise_with_message(Net::IMAP::DataFormatError,
                                "512.0 is not a valid number64") do
        imap.setquota "INBOX", 512.0
      end

      assert_raise_with_message(Net::IMAP::DataFormatError,
                                '"512 620" is not a valid number64') do
        imap.setquota "INBOX", "512 620"
      end

      assert_raise_with_message(Net::IMAP::DataFormatError,
                                /must not contain atom-specials/) do
        imap.setquota "INBOX", ["[foo]", 620]
      end

      assert_raise_with_message(Net::IMAP::DataFormatError,
                                "nil is not a valid number64") do
        imap.setquota "INBOX", ["foo", 620, :extra]
      end

      assert_raise_with_message(Net::IMAP::DataFormatError,
                                /must not contain atom-specials/) do
        imap.setquota "INBOX", [["[foo]", 620]]
      end

      assert_raise_with_message(Net::IMAP::DataFormatError,
                                '"bar" is not a valid number64') do
        imap.setquota "INBOX", [["foo", "bar"]]
      end

      assert_implicit_ary_type_error do
        imap.setquota "INBOX", [["foo", 123], "bar", 1234]
      end

      assert_raise_with_message(ArgumentError,
                                /expected .*a nested array of .*arrays/) do
        imap.setquota "INBOX", [["foo", 1234, "bar"]]
      end
    end
  end
end
