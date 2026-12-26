require "./accessor"
require "./validator"

module Glean
  # Shared base for Fields with different value types.
  abstract class Field
    getter key : String

    def initialize(@key : String)
    end

    # Reload the draft when a new run starts.
    abstract def reset_for_run : Nil

    # Report whether an initial value was explicitly provided.
    abstract def has_initial_value? : Bool

    # Report whether blank input can use a default.
    abstract def has_default? : Bool

    # Returns the current correction feedback message, if any.
    abstract def rejection : ValidationError?

    # Validate and write the draft.
    # Returns false if validation rejects the draft. Raise on execution failure.
    abstract def accept : Bool

    # Return if navigation should skip this Field or not.
    # Skipped Fields can still display content.
    abstract def skippable? : Bool

    # Return all config errors without validating the draft or reading the accessor.
    abstract def config_errors : Array(String)
  end

  # Shared typed storage for `Field`'s holding values.
  #
  # Assigning a new draft doesn't write to the accessor. Mutable objects keep regular Crystal behavior.
  abstract class ValueField(T) < Field
    @accessor : Accessor(T)
    @draft : T
    @initial_value : T
    @has_initial_value : Bool
    @default_enabled : Bool = true
    @bound : Bool = false
    @validators : Array(Validator(T)) = [] of Validator(T)
    @accepted : Bool = false

    getter draft : T
    getter rejection : ValidationError? = nil

    # Initialize the field identified by **key** with **seed** as its starting value.
    #
    # Pass **explicit_initial** as `false` when **seed** is only a built-in starting value.
    def initialize(
      key : String,
      seed : T,
      *,
      explicit_initial : Bool = true,
    )
      # I guess we have to wire up to the parent's initialization.
      super(key)
      @accessor = EmbeddedAccessor(T).new(seed)
      @draft = seed
      @initial_value = seed
      @has_initial_value = explicit_initial
    end

    # Change the draft to **value** without writing to the accessor.
    # Clears old feedback and lets another acceptance attempt try to run.
    def draft=(value : T) : T
      @draft = value
      @rejection = nil
      @accepted = false
      value
    end

    # Check if the initial_value is set.
    def has_initial_value? : Bool
      @has_initial_value
    end

    # Check if this has a default value and if it is enabled.
    #
    # Used to distinguish between an explicit `nil` vs default not being set.
    def has_default? : Bool
      @has_initial_value && @default_enabled
    end

    # Fields with a value require user input and thus can't be skipped.
    def skippable? : Bool
      false
    end

    # Return config errors in the order that validators were added.
    def config_errors : Array(String)
      @validators.flat_map(&.config_errors)
    end

    # Return the enabled default, or nil if no default is enabled
    #
    # Use `has_default?` to distinguish between explicit nil vs no default set.
    def default_value : T?
      @initial_value if has_default?
    end

    # Enable or disable blank-input default acceptance.
    # Retains the initial value even when default acceptance is enabled.
    def with_default_acceptance(enabled : Bool) : self
      @default_enabled = enabled
      self
    end

    # Load the value bound to **accessor** as both draft and explicit initial value.
    # A failed read leaves the existing Field state unmodified.
    def bind(accessor : BoundAccessor(T)) : self
      value = accessor.read(key)

      @accessor = accessor
      @draft = value
      @initial_value = value
      @has_initial_value = true
      @bound = true
      @rejection = nil
      @accepted = false
      self
    end

    # Reload the draft from the current `accessor` value and refresh the Field's feedback state for a new run.
    #
    # A failed read leaves the existing Field state unmodified. Doesn't change the draft or default
    def reset_for_run : Nil
      value = @accessor.read(key)

      @draft = value
      @initial_value = value if @bound
      @rejection = nil
      @accepted = false
      nil
    end

    # Append a **validator** to the list of validators.
    #
    # Validators run in the order added. The next acceptance try runs the full list again.
    def with_validator(validator : Validator(T)) : self
      @validators << validator
      @rejection = nil
      @accepted = false
      self
    end

    # Append a caller-provided **validation** block to the list of validators.
    def with_validator(&validation : T -> ValidationError?) : self
      with_validator(Validator(T).new(&validation))
    end

    # Validate the draft a single time and write it.
    #
    # Success is idempotent, so repeated calls after success do not trigger a re-validation or write.
    # Rejection leaves both the draft and the accessor unchanged.
    def accept : Bool
      return true if @accepted

      errors = config_errors
      unless errors.empty?
        raise ArgumentError.new(errors.join("; "))
      end

      @validators.each do |validator|
        feedback = evaluate_validator(validator)

        if feedback
          @rejection = feedback
          return false
        end
      end

      @accessor.write(@draft, key)

      @rejection = nil
      @accepted = true
      true
    end

    # Pre-run the **validator** against a draft, wrapping only validation exceptions.
    private def evaluate_validator(validator : Validator(T)) : ValidationError?
      validator.call(@draft)
    rescue ex : Exception
      raise ValidationExecutionError.new(key, ex)
    end
  end
end
