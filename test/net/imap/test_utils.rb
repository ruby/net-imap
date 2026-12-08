# frozen_string_literal: true

require "net/imap/utils"
require "test/unit"

class UtilsTest < Net::IMAP::TestCase
  include Net::IMAP::Utils

  test "#implicit_ary" do
    assert_equal [1, 2, 3], implicit_ary([1, 2, 3])
    assert_equal [],        implicit_ary(Array.new)

    ary = Object.new
    def ary.to_ary = %w[foo bar baz]
    assert_equal %w[foo bar baz], implicit_ary(ary)

    assert_implicit_ary_type_error do implicit_ary(nil)        end
    assert_implicit_ary_type_error do implicit_ary(true)       end
    assert_implicit_ary_type_error do implicit_ary(false)      end
    assert_implicit_ary_type_error do implicit_ary({})         end
    assert_implicit_ary_type_error do implicit_ary(123)        end
    assert_implicit_ary_type_error do implicit_ary("123")      end
    assert_implicit_ary_type_error do implicit_ary(:sym)       end
    assert_implicit_ary_type_error do implicit_ary(Class)      end
    assert_implicit_ary_type_error do implicit_ary(Object.new) end

    broken = Object.new
    def broken.to_ary = :wat
    assert_raise(TypeError) do implicit_ary(broken) end
  end

  test "#implicit_hash" do
    assert_equal({foo: :bar}, implicit_hash(foo: :bar))
    assert_equal({},          implicit_hash(Hash.new))

    hash = Object.new
    def hash.to_hash = {1 => 2}
    assert_equal({1 => 2}, implicit_hash(hash))

    assert_implicit_hash_type_error do implicit_hash(nil)        end
    assert_implicit_hash_type_error do implicit_hash(true)       end
    assert_implicit_hash_type_error do implicit_hash(false)      end
    assert_implicit_hash_type_error do implicit_hash([])         end
    assert_implicit_hash_type_error do implicit_hash(123)        end
    assert_implicit_hash_type_error do implicit_hash("123")      end
    assert_implicit_hash_type_error do implicit_hash(:sym)       end
    assert_implicit_hash_type_error do implicit_hash(Class)      end
    assert_implicit_hash_type_error do implicit_hash(Object.new) end

    broken = Object.new
    def broken.to_hash = :wat
    assert_raise(TypeError) do implicit_hash(broken) end
  end

  test "#implicit_int" do
    assert_equal 0,    implicit_int(0)
    assert_equal(-123, implicit_int(-123))
    assert_equal 4567, implicit_int(4567)
    assert_equal 1,    implicit_int(1.23)

    int = Object.new
    def int.to_int = 890
    assert_equal 890, implicit_int(int)

    assert_implicit_int_type_error do implicit_int(nil)        end
    assert_implicit_int_type_error do implicit_int(true)       end
    assert_implicit_int_type_error do implicit_int(false)      end
    assert_implicit_int_type_error do implicit_int([])         end
    assert_implicit_int_type_error do implicit_int({})         end
    assert_implicit_int_type_error do implicit_int("123")      end
    assert_implicit_int_type_error do implicit_int(:sym)       end
    assert_implicit_int_type_error do implicit_int(Class)      end
    assert_implicit_int_type_error do implicit_int(Object.new) end

    broken = Object.new
    def broken.to_int = :wat
    assert_raise(TypeError) do implicit_int(broken) end
  end

  test "#implicit_str" do
    assert_equal "foo", implicit_str("foo")
    assert_equal "",    implicit_str(String.new)

    str = Object.new
    def str.to_str = "bar"
    assert_equal "bar", implicit_str(str)

    assert_implicit_str_type_error do implicit_str(nil)        end
    assert_implicit_str_type_error do implicit_str(true)       end
    assert_implicit_str_type_error do implicit_str(false)      end
    assert_implicit_str_type_error do implicit_str([])         end
    assert_implicit_str_type_error do implicit_str({})         end
    assert_implicit_str_type_error do implicit_str(123)        end
    assert_implicit_str_type_error do implicit_str(:sym)       end
    assert_implicit_str_type_error do implicit_str(Class)      end
    assert_implicit_str_type_error do implicit_str(Object.new) end

    broken = Object.new
    def broken.to_str = :wat
    assert_raise(TypeError) do implicit_str(broken) end
  end

end
