require "./errors"

module Glean
  # Check a value with deferred validation, collect and report any invalid configuration settings.
  class Validator(T)
    @validation : Proc(T, ValidationError?)
    @config_errors : Array(String)

    # Store the **validation** callback and a copy of accrued validator **config_errors** messages.
    # Does not actually call the referenced callback.
    def initialize(
      config_errors : Enumerable(String) = [] of String,
      &validation : T -> ValidationError?
    )
      @validation = validation
      @config_errors = config_errors.to_a.dup
    end

    # Return a new array of collected `config_errors` messages.
    def config_errors : Array(String)
      @config_errors.dup
    end

    # Apply the stored validation callback against **value**.
    #
    # Returns nil for valid input, or correction feedback for invalid input.
    # Raises if the validator itself has invalid settings.
    def call(value : T) : ValidationError?
      unless @config_errors.empty?
        raise ArgumentError.new(@config_errors.join("; "))
      end
      @validation.call(value)
    end
  end
end
