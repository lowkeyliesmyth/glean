require "../spec_helper"

class AcceptanceTestField(T) < Glean::ValueField(String)
end

describe "Field acceptance during callbacks" do
  it "prevents a validator from replacing a valid draft before the write" do
    state = "initial"
    writes = [] of String
    checks = 0
    replace_draft = true

    getter = -> { state }
    setter = ->(value : String) {
      writes << value
      state = value
      nil
    }

    field = AcceptanceTestField.new("name", "")
    field.bind(Glean::BoundAccessor(String).new(getter, setter))
    field.with_validator(Glean::Validators.not_empty)

    field.with_validator do |_value|
      checks += 1
      field.draft = "" if replace_draft
      nil
    end

    field.draft = "Finn"

    error = expect_raises(Glean::ValidationExecutionError) do
      field.accept
    end

    error.field_key.should eq("name")
    error.cause.should be_a(Glean::FieldStateError)
    error.cause.as(Glean::FieldStateError).field_key.should eq("name")

    field.draft.should eq("Finn")
    field.rejection.should be_nil
    state.should eq("initial")
    writes.should be_empty
    checks.should eq(1)

    replace_draft = false

    field.accept.should be_true
    field.accept.should be_true

    checks.should eq(2)
    writes.should eq(["Finn"])
    state.should eq("Finn")
  end

  it "prevents a setter from accepting the same draft recursively" do
    state = "initial"
    writes = 0
    checks = 0
    nested = true

    field = AcceptanceTestField.new("name", "")

    getter = -> { state }
    setter = ->(value : String) {
      writes += 1

      if nested
        nested = false
        field.accept
      end

      state = value
      nil
    }

    field.bind(Glean::BoundAccessor(String).new(getter, setter))

    field.with_validator do |_value|
      checks += 1
      nil
    end

    field.draft = "Finn"

    error = expect_raises(Glean::AccessorWriteError) do
      field.accept
    end

    error.field_key.should eq("name")
    error.cause.should be_a(Glean::FieldStateError)
    error.cause.as(Glean::FieldStateError).field_key.should eq("name")

    writes.should eq(1)
    checks.should eq(1)
    state.should eq("initial")
    field.draft.should eq("Finn")
    field.rejection.should be_nil

    field.accept.should be_true
    field.accept.should be_true

    writes.should eq(2)
    checks.should eq(2)
    state.should eq("Finn")
  end

  it "keeps the restriction active after a callback catches a nested error" do
    state = "initial"
    writes = [] of String
    nested = true
    failures = [] of Glean::FieldStateError

    getter = -> { state }
    setter = ->(value : String) {
      writes << value
      state = value
      nil
    }

    field = AcceptanceTestField.new("name", "")
    field.bind(Glean::BoundAccessor(String).new(getter, setter))

    field.with_validator do |_value|
      if nested
        nested = false

        begin
          field.accept
        rescue ex : Glean::FieldStateError
          failures << ex
        end

        begin
          field.draft = ""
        rescue ex : Glean::FieldStateError
          failures << ex
        end
      end

      nil
    end

    field.draft = "Finn"

    field.accept.should be_true

    failures.size.should eq(2)
    failures.each(&.field_key.should(eq("name")))

    writes.should eq(["Finn"])
    state.should eq("Finn")
    field.draft.should eq("Finn")
  end

  it "prevents reset and rebinding before either getter runs" do
    reads = 0
    replacement_reads = 0

    getter = -> {
      reads += 1
      "initial"
    }

    replacement_getter = -> {
      replacement_reads += 1
      "replacement"
    }

    setter = ->(_value : String) { nil }

    field = AcceptanceTestField.new("name", "")
    field.bind(Glean::BoundAccessor(String).new(getter, setter))

    replacement = Glean::BoundAccessor(String).new(
      replacement_getter,
      setter
    )

    field.with_validator do |_value|
      expect_raises(Glean::FieldStateError) do
        field.reset_for_run
      end

      expect_raises(Glean::FieldStateError) do
        field.bind(replacement)
      end

      nil
    end

    field.draft = "Finn"
    field.accept.should be_true

    reads.should eq(1)
    replacement_reads.should eq(0)
    field.draft.should eq("Finn")
    field.default_value.should eq("initial")
  end

  it "prevents changes to default acceptance and validator registration" do
    field = AcceptanceTestField.new("name", "Finn")

    field.with_validator do |_value|
      expect_raises(Glean::FieldStateError) do
        field.with_default_acceptance(false)
      end

      expect_raises(Glean::FieldStateError) do
        field.with_validator(Glean::Validators.min_length(-1))
      end

      expect_raises(Glean::FieldStateError) do
        field.with_validator { |_draft| nil }
      end

      nil
    end

    field.accept.should be_true

    field.has_default?.should be_true
    field.default_value.should eq("Finn")
    field.config_errors.should be_empty
  end

  it "allows a validator to inspect the Field during acceptance" do
    field = AcceptanceTestField.new("name", "initial")

    field.with_validator do |value|
      field.key.should eq("name")
      field.draft.should eq(value)
      field.has_initial_value?.should be_true
      field.has_default?.should be_true
      field.default_value.should eq("initial")
      field.rejection.should be_nil
      field.skippable?.should be_false
      field.config_errors.should be_empty
      nil
    end

    field.draft = "Finn"

    field.accept.should be_true
  end

  it "allows a setter to inspect the Field but prevents changes" do
    state = "initial"
    field = AcceptanceTestField.new("name", "")

    getter = -> { state }
    setter = ->(value : String) {
      field.draft.should eq(value)
      field.key.should eq("name")

      expect_raises(Glean::FieldStateError) do
        field.draft = "replacement"
      end

      expect_raises(Glean::FieldStateError) do
        field.reset_for_run
      end

      state = value
      nil
    }

    field.bind(Glean::BoundAccessor(String).new(getter, setter))
    field.draft = "Finn"

    field.accept.should be_true

    state.should eq("Finn")
    field.draft.should eq("Finn")
  end

  it "releases the restriction after validation rejection" do
    field = AcceptanceTestField.new("name", "")
    field.with_validator(Glean::Validators.not_empty)

    field.accept.should be_false
    field.rejection.should be_a(Glean::ValidationError)

    field.draft = "Finn"
    field.with_default_acceptance(false)

    field.accept.should be_true
    field.rejection.should be_nil
    field.has_default?.should be_false
  end

  it "releases the restriction after a config error" do
    field = AcceptanceTestField.new("name", "")
    field.with_validator(Glean::Validators.min_length(-1))

    expect_raises(ArgumentError) do
      field.accept
    end

    field.draft = "Finn"
    field.with_default_acceptance(false)

    field.draft.should eq("Finn")
    field.has_default?.should be_false
  end

  it "allows changes to another Field during validation" do
    first = AcceptanceTestField.new("first", "Finn")
    second = AcceptanceTestField.new("second", "Jake")

    first.with_validator do |_value|
      second.draft = "Marceline"
      nil
    end

    first.accept.should be_true

    first.draft.should eq("Finn")
    second.draft.should eq("Marceline")
  end

  it "leaves the draft unaccepted when a setter changes state before failing" do
    state = "initial"
    writes = 0
    failing = true

    field = AcceptanceTestField.new("name", "")

    getter = -> { state }
    setter = ->(value : String) {
      writes += 1
      state = value
      field.draft = "replacement" if failing
      nil
    }

    field.bind(Glean::BoundAccessor(String).new(getter, setter))
    field.draft = "Finn"

    error = expect_raises(Glean::AccessorWriteError) do
      field.accept
    end

    error.field_key.should eq("name")
    error.cause.should be_a(Glean::FieldStateError)

    state.should eq("Finn")
    writes.should eq(1)
    field.draft.should eq("Finn")
    field.rejection.should be_nil

    failing = false

    field.accept.should be_true
    field.accept.should be_true

    writes.should eq(2)
  end
end
