# frozen_string_literal: true

require "net/imap"
require "test/unit"

class QuotaDataTest < Net::IMAP::TestCase
  QuotaData     = Net::IMAP::QuotaData

  DataFormatError = Net::IMAP::DataFormatError

  test "#initialize validates arguments" do
    assert_raise(TypeError) do QuotaData[123456, nil] end
    assert_raise(TypeError) do QuotaData["root", "invalid"] end
    assert_raise(TypeError) do QuotaData["root", ["invalid"]] end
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

    resources = [QuotaData::Resource["STORAGE", 10_000, 99],
                 QuotaData::Resource["MESSAGE",    100,  2]]
    quota = QuotaData["quota-root", resources]
    assert_same quota.resources, resources
    assert quota.quota_root.frozen?

    assert_raise(TypeError) do QuotaData["quota-root", [["storage", 10, 1]]] end
  end

  class ResourceTest < Net::IMAP::TestCase

    test "#initialize validates arguments" do
      assert_raise(NoMethodError) do QuotaData::Resource[nil, 999,   0] end
      assert_raise(NoMethodError) do QuotaData::Resource[123, 999,   0] end
      assert_raise(ArgumentError) do QuotaData::Resource["name", nil,   0] end
      assert_raise(ArgumentError) do QuotaData::Resource["name", "1",   0] end
      assert_raise(ArgumentError) do QuotaData::Resource["name", 456, nil] end
      assert_raise(ArgumentError) do QuotaData::Resource["name", 456, "2"] end
    end

    test "#name is an implicitly frozen string" do
      resource = QuotaData::Resource["name", 1000, 0]
      assert_same "name", resource.name
      assert resource.name.frozen?
    end
  end

end
