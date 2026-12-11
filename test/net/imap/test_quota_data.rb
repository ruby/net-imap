# frozen_string_literal: true

require "net/imap"
require "test/unit"

class QuotaDataTest < Net::IMAP::TestCase
  QuotaData     = Net::IMAP::QuotaData
  MailboxQuota  = Net::IMAP::MailboxQuota

  DataFormatError = Net::IMAP::DataFormatError

  test "#initialize validates arguments" do
    assert_raise(TypeError) do QuotaData[123456, nil] end
    assert_raise(TypeError) do QuotaData["root", "invalid"] end
    assert_raise(TypeError) do QuotaData["root", ["invalid"]] end
  end

  test "#initialize defaults to empty resources" do
    quota = QuotaData["root"]
    assert_equal [], quota.resources
    assert quota.resources.frozen?
  end

  test "#quota_root is an implicitly frozen string" do
    quota = QuotaData["quota-root", nil]
    assert_same quota.quota_root, "quota-root"
    assert quota.quota_root.frozen?
  end

  test "#resources is an implicitly frozen array of QuotaData::Resource data" do
    quota = QuotaData["quota-root", nil]
    assert_equal quota.resources, []
    assert quota.quota_root.frozen?

    resources = []
    quota = QuotaData["quota-root", resources]
    assert_same quota.resources, resources
    assert quota.quota_root.frozen?

    resources = [QuotaData::Resource["STORAGE", 99, 10_000],
                 QuotaData::Resource["MESSAGE",  2,    100]]
    quota = QuotaData["quota-root", resources]
    assert_same quota.resources, resources
    assert quota.quota_root.frozen?

    assert_raise(TypeError) do QuotaData["quota-root", [["storage", 10, 1]]] end
  end

  test "#[resource_name]" do
    resources = []
    quota = QuotaData["root", resources]
    assert_nil quota["storage"]
    assert_nil quota["message"]

    resources = [storage = QuotaData::Resource["STORAGE", 99, 10_000],
                 message = QuotaData::Resource["MESSAGE",  2,    100]]
    quota = QuotaData["root", resources]
    assert_same storage, quota["storage"]
    assert_same message, quota["message"]
    assert_same storage, quota[:storage]
    assert_same storage, quota[:STORAGE]

    resources += [annotation = QuotaData::Resource["ANNOTATION-STORAGE", 99, 9]]
    quota = QuotaData["root", resources]
    assert_same storage, quota["storage"]
    assert_same message, quota["message"]
    assert_same storage, quota[:storage]
    assert_same storage, quota[:STORAGE]
    assert_same annotation, quota["ANNOTATION-STORAGE"]
    assert_same annotation, quota[:annotation_storage]
  end

  test "resource attribute accessors" do
    resources = []
    quota = QuotaData["root", resources]
    assert_nil quota.storage
    assert_nil quota.message
    assert_nil quota.mailbox
    assert_nil quota.annotation_storage

    resources = [storage = QuotaData::Resource["STORAGE", 99, 10_000],
                 message = QuotaData::Resource["MESSAGE",  2,    100]]
    quota = QuotaData["root", resources]
    assert_same storage, quota.storage
    assert_same message, quota.message
    assert_nil quota.mailbox
    assert_nil quota.annotation_storage

    resources += [mailbox = QuotaData::Resource["MAILBOX", 9, 99]]
    quota = QuotaData["root", resources]
    assert_same storage, quota.storage
    assert_same message, quota.message
    assert_same mailbox, quota.mailbox
    assert_nil quota.annotation_storage

    resources += [annotation = QuotaData::Resource["ANNOTATION-STORAGE", 9, 99]]
    resources -= [mailbox, message]
    quota = QuotaData["root", resources]
    assert_same storage,    quota.storage
    assert_same annotation, quota.annotation_storage
    assert_nil quota.message
    assert_nil quota.mailbox
  end

  data "empty", {
    quota_data: QuotaData.new("empty"),
    default_result: {},
    usage_result:   {},
    limit_result:   {},
    block_yielded:  [],
    block_result:   {},
  }

  data "non-empty", {
    quota_data: QuotaData.new("non-empty", [
      QuotaData::Resource["FOO", 12,  100],
      QuotaData::Resource["BAR", 99, 1000],
    ]),
    default_result: {foo: {usage: 12, limit: 100}, bar: {usage: 99, limit: 1000}},
    usage_result:   {foo:  12, bar:   99},
    limit_result:   {foo: 100, bar: 1000},
    block_result:   {"FOO" => 88, "BAR" => 901},
    block_yielded:  [
      QuotaData::Resource["FOO", 12,  100],
      QuotaData::Resource["BAR", 99, 1000],
    ],
  }

  data "resource name translation", {
    quota_data: QuotaData.new("non-empty", [
      QuotaData::Resource["A-B-C", 1, 111],
      QuotaData::Resource["I_J_K", 2, 222],
      QuotaData::Resource["x_Y-z", 3, 333],
    ]),
    default_result: {a_b_c:     {usage: 1, limit: 111},
                     "I_J_K" => {usage: 2, limit: 222},
                     "X_Y-Z" => {usage: 3, limit: 333}},
    usage_result:   { a_b_c:      1, "I_J_K" =>   2, "X_Y-Z" =>   3},
    limit_result:   { a_b_c:    111, "I_J_K" => 222, "X_Y-Z" => 333},
    block_result:   {"A-B-C" => 110, "I_J_K" => 220, "x_Y-z" => 330},
    block_yielded:  [
      QuotaData::Resource["A-B-C", 1, 111],
      QuotaData::Resource["I_J_K", 2, 222],
      QuotaData::Resource["x_Y-z", 3, 333],
    ],
  }

  test "#to_h" do |data|
    quota   = data.fetch(:quota_data)
    yielded = []
    block   = -> { yielded << _1; [_1.name, _1.limit - _1.usage] }
    assert_equal data.fetch(:default_result), quota.to_h
    assert_equal data.fetch(:usage_result),   quota.to_h(:usage)
    assert_equal data.fetch(:limit_result),   quota.to_h(:limit)
    assert_equal data.fetch(:block_result),   quota.to_h(&block)
    assert_equal data.fetch(:block_yielded),  yielded

    assert_raise(ArgumentError) do quota.to_h(nil)        end
    assert_raise(ArgumentError) do quota.to_h(:default)   end
    assert_raise(ArgumentError) do quota.to_h(:other)     end
    assert_raise(ArgumentError) do quota.to_h(:usage) { } end
  end

  data "empty", {
    quote_data: QuotaData.new("a", []),
    expected:   MailboxQuota.new("a", nil, nil),
  }, keep: true

  data "STORAGE only", {
    quote_data: QuotaData.new("b", [QuotaData::Resource["STORAGE", 12, 1000]]),
    expected:   MailboxQuota.new("b", "12", "1000"),
  }, keep: true

  data "non-STORAGE only", {
    quote_data:       QuotaData.new("c", [QuotaData::Resource["MESSAGE", 2, 400]]),
    bug_compatible:   MailboxQuota.new("c", "2", "400"),
    storage_or_nil:   MailboxQuota.new("c", nil, nil),
    storage_or_first: MailboxQuota.new("c", "2", "400"),
    warning:          true
  }, keep: true

  data "multi with STORAGE", {
    quote_data: QuotaData.new("d", [
      QuotaData::Resource["MESSAGE", 56, 1234],
      QuotaData::Resource["STORAGE", 99, 9999],
    ]),
    bug_compatible:   :raise,
    storage_or_nil:   MailboxQuota.new("d", "99", "9999"),
    storage_or_first: MailboxQuota.new("d", "99", "9999"),
    warning:          true
  }, keep: true

  data "multi without STORAGE", {
    quote_data: QuotaData.new("e", [
      QuotaData::Resource["MESSAGE", 12, 1000],
      QuotaData::Resource["MAILBOX",  2,  500],
    ]),
    bug_compatible:   :raise,
    storage_or_nil:   MailboxQuota.new("e", nil, nil),
    storage_or_first: MailboxQuota.new("e", "12", "1000"),
    warning:          true
  },
  keep: true

  def self.test_to_deprecated_mailbox_quota(behavior)
    test "#to_deprecated_mailbox_quota(%p)" % [behavior] do |data|
      quote_data = data.fetch(:quote_data)
      expected   = data.fetch(behavior) { data.fetch(:expected) }

      if expected == :raise
        assert_raise(DataFormatError) do
          quote_data.to_deprecated_mailbox_quota(behavior)
        end
      else
        warning = expected_convert_warning(behavior, data)
        actual  = assert_warn(warning) {
          quote_data.to_deprecated_mailbox_quota(behavior)
        }
        assert_equal expected, actual
      end
    end
  end

  test_to_deprecated_mailbox_quota(:bug_compatible)
  test_to_deprecated_mailbox_quota(:storage_or_nil)
  test_to_deprecated_mailbox_quota(:storage_or_first)

  def expected_convert_warning(type, data)
    return "" if type == :bug_compatible
    warning = data.fetch(:warning, "")
    return warning unless warning == true
    /Converting .* with non-STORAGE resources .* \(#{type.inspect}\)/
  end

  class ResourceTest < Net::IMAP::TestCase

    test "#initialize validates arguments" do
      assert_raise(NoMethodError) do QuotaData::Resource[nil,      0, 999] end
      assert_raise(NoMethodError) do QuotaData::Resource[123,      0, 999] end
      assert_raise(ArgumentError) do QuotaData::Resource["name",   0, nil] end
      assert_raise(ArgumentError) do QuotaData::Resource["name",   0, "1"] end
      assert_raise(ArgumentError) do QuotaData::Resource["name", nil, 456] end
      assert_raise(ArgumentError) do QuotaData::Resource["name", "2", 456] end
    end

    test "#name is an implicitly frozen string" do
      resource = QuotaData::Resource["name", 0, 1000]
      assert_same "name", resource.name
      assert resource.name.frozen?
    end
  end

end
