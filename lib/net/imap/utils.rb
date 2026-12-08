# frozen_string_literal: true
# shareable_constant_value: literal

# :enddoc:

module Net
  class IMAP < Protocol

    # INTERNAL utility methods.  API is unstable and subject to change.
    module Utils
      module_function

      # Something like this exists in ruby's C API.  Why not in ruby's ruby?
      def implicit_convert(type, input)
        type.try_convert(input) or
          raise TypeError, case input
            when nil
              "no implicit conversion from %p to %s" % [input, type]
            when true, false
              "no implicit conversion of %p into %s" % [input, type]
            else
              "no implicit conversion of %s into %s" % [input.class.name, type]
            end
      end

      def implicit_ary(input)  = implicit_convert(Array,   input)
      def implicit_hash(input) = implicit_convert(Hash,    input)
      def implicit_int(input)  = implicit_convert(Integer, input)
      def implicit_str(input)  = implicit_convert(String,  input)

      if defined?(Ractor.shareable_proc)
        def shareable
          case obj = yield
          when Proc
            Ractor.shareable_proc(&obj)
          else
            Ractor.make_shareable obj
          end
        end

      # simplecov:disable
      elsif defined?(Ractor.make_shareable)
        def shareable(&b)
          obj = nil.instance_eval(&b).freeze
          Ractor.make_shareable obj
        end
      else
        def shareable(&b) nil.instance_eval(&b).freeze end
      end
      # simplecov:enable

    end
  end
end
