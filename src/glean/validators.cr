require "./validator"

module Glean
  module Validators
    # Accepts any string and returns correction feedback if the string is empty.
    def self.not_empty : Validator(String)
      Validator(String).new do |value|
        ValidationError.new("input can't be empty") if value.empty?
      end
    end

    # Accepts an exact, case-sensitive string match of the supplied **values**.
    #
    # An empty list matches nothing.
    def self.one_of(values : Enumerable(String)) : Validator(String)
      allowed = values.to_a.dup

      Validator(String).new do |value|
        unless allowed.includes?(value)
          ValidationError.new("invalid option: #{value}")
        end
      end
    end

    # Accept strings with at least **min** graphemes.
    #
    # Negative values are considered a config error.
    def self.min_length(min : Int32) : Validator(String)
      errors = [] of String
      errors << "min length must be positive" if min < 0

      Validator(String).new(errors) do |value|
        if grapheme_count(value) < min
          ValidationError.new("input must be at least #{min} characters")
        end
      end
    end

    # Accept strings with at most **max** graphemes.
    #
    # Negative values are considered a config error.
    def self.max_length(max : Int32) : Validator(String)
      errors = [] of String
      errors << "max length must be positive" if max < 0

      Validator(String).new(errors) do |value|
        if grapheme_count(value) > max
          ValidationError.new("input must be less than #{max} characters")
        end
      end
    end

    # Inclusively accept strings between **min** and **max** graphemes.
    #
    # Negative values or min exceeding the max are considered config errors.
    def self.length(min : Int32, max : Int32) : Validator(String)
      errors = [] of String
      errors << "min length must be positive" if min < 0
      errors << "max length must be positive" if max < 0
      errors << "min length must be less than max" if min > max

      Validator(String).new(errors) do |value|
        count = grapheme_count(value)

        if count < min
          ValidationError.new("input must be at least #{min} characters")
        elsif count > max
          ValidationError.new("input must be less than #{max} characters")
        end
      end
    end

    # Count the user-visible grapheme characters in **value**.
    private def self.grapheme_count(value : String) : Int32
      count = 0
      value.each_grapheme { count += 1 }
      count
    end
  end
end
