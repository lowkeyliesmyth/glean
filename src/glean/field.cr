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
    # Has this draft already been successfully written
    @accepted : Bool = false
    # Is validation or writing currently underway
    @accepting : Bool = false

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
      ensure_not_accepting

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
      ensure_not_accepting

      @default_enabled = enabled
      self
    end

    # Load the value bound to **accessor** as both draft and explicit initial value.
    # A failed read leaves the existing Field state unmodified.
    def bind(accessor : BoundAccessor(T)) : self
      ensure_not_accepting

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
      ensure_not_accepting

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
      ensure_not_accepting

      @validators << validator
      @rejection = nil
      @accepted = false
      self
    end

    # Append a caller-provided **validation** block to the list of validators.
    def with_validator(&validation : T -> ValidationError?) : self
      with_validator(Validator(T).new(&validation))
    end

    # Validate and write the draft once.
    #
    # Callbacks can inspect this Field but can't change it during the acceptance process.
    # Success is idempotent, so repeated calls after success return true without another validation pass or write.
    def accept : Bool
      ensure_not_accepting
      return true if @accepted

      @accepting = true

      begin
        validate_and_commit
      ensure
        @accepting = false
      end
    end

    # Run validators in order and stop at the first rejection.
    # Mark the draft as accepted only after the accessor write is confirmed successful.
    private def validate_and_commit : Bool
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

    # Prevent callbacks from changing this Field during the acceptance process.
    private def ensure_not_accepting : Nil
      raise FieldStateError.new(key) if @accepting
    end
  end
end
