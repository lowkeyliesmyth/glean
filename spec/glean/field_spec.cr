require "../spec_helper"

class StorageTestField(T) < Glean::ValueField(T)
end

describe Glean::ValueField do
  it "allows different value types in one field collection" do
    text = StorageTestField(String).new("name", "Finn")
    enabled = StorageTestField(Bool).new("enabled", false)
    fields = [text, enabled] of Glean::Field

    fields.each do |field|
      field.reset_for_run
      field.accept.should be_true
      field.rejection.should be_nil
    end

    text.draft.should eq("Finn")
    enabled.draft.should be_false
  end

  it "distinguishes a builtin seed from an explicit initial value" do
    seed = StorageTestField(String).new("seed", "", explicit_initial: false)
    initial = StorageTestField(String).new("initial", "")

    seed.has_initial_value?.should be_false
    seed.has_default?.should be_false

    initial.has_initial_value?.should be_true
    initial.has_default?.should be_true
    initial.default_value.should eq("")
  end

  it "preserves explicit false, zero, and empty defaults" do
    enabled = StorageTestField(Bool).new("enabled", false)
    count = StorageTestField(Int32).new("count", 0)
    text = StorageTestField(String).new("text", "")
    tags = StorageTestField(Array(String)).new("tags", [] of String)
    optional = StorageTestField(String?).new("optional", nil)

    fields = [enabled, count, text, tags, optional] of Glean::Field
    fields.each(&.has_default?.should(be_true))

    enabled.default_value.should be_false
    count.default_value.should eq(0)
    text.default_value.should eq("")
    tags.default_value.should eq([] of String)
    optional.default_value.should be_nil
  end

  it "validates in order and only writes once upon success" do
    state = "initial"
    writes = [] of String
    checks = [] of String
    getter = -> { state }
    setter = ->(value : String) {
      writes << value
      state = value
      nil
    }
    field = StorageTestField(String).new("name", "")
    field.bind(Glean::BoundAccessor(String).new(getter, setter))
    field.with_validator do |_val|
      checks << "first"
      nil
    end
    field.with_validator do |_val|
      checks << "second"
      nil
    end

    field.draft = "Finn"
    state.should eq("initial")

    field.accept.should be_true
    field.accept.should be_true

    checks.should eq(["first", "second"])
    writes.should eq(["Finn"])
    state.should eq("Finn")

    field.draft = "Finn"
    field.accept.should be_true

    writes.should eq(["Finn", "Finn"])
    checks.should eq(["first", "second", "first", "second"])
  end

  it "keeps a rejected draft and accepts a later correction" do
    state = "initial"
    writes = [] of String
    later_checks = 0
    getter = -> { state }
    setter = ->(value : String) {
      writes << value
      state = value
      nil
    }

    field = StorageTestField(String).new("name", "")
    field.bind(Glean::BoundAccessor(String).new(getter, setter))
    field.with_validator(Glean::Validators.not_empty)
    field.with_validator do |_val|
      later_checks += 1
      nil
    end

    field.draft = ""
    field.accept.should be_false

    field.draft.should eq("")
    field.rejection.not_nil!.message.should eq("input can't be empty") # ameba:disable Lint/NotNil
    state.should eq("initial")
    writes.should be_empty
    later_checks.should eq(0)

    field.draft = "Finn"
    field.rejection.should be_nil
    field.accept.should be_true

    state.should eq("Finn")
    writes.should eq(["Finn"])
    later_checks.should eq(1)
  end

  it "wraps validator exceptions without writing the proposed draft" do
    state = "initial"
    writes = 0
    cause = Exception.new("validator failed")
    failing = true
    getter = -> { state }
    setter = ->(value : String) {
      writes += 1
      state = value
      nil
    }

    field = StorageTestField(String).new("name", "")
    field.bind(Glean::BoundAccessor(String).new(getter, setter))
    field.with_validator do |_val|
      raise cause if failing
      nil
    end
    field.draft = "candidate"

    error = expect_raises(Glean::ValidationExecutionError) do
      field.accept
    end

    error.field_key.should eq("name")
    error.cause.should be(cause)
    field.draft.should eq("candidate")
    field.rejection.should be_nil
    state.should eq("initial")
    writes.should eq(0)

    failing = false
    field.accept.should be_true
    writes.should eq(1)
  end

  it "doesn't mark a failed write as accepted" do
    state = "initial"
    calls = 0
    failing = true
    cause = Exception.new("setter failed")
    getter = -> { state }
    setter = ->(value : String) {
      calls += 1
      raise cause if failing
      state = value
      nil
    }
    field = StorageTestField(String).new("name", "")
    field.bind(Glean::BoundAccessor(String).new(getter, setter))
    field.draft = "candidate"

    error = expect_raises(Glean::AccessorWriteError) do
      field.accept
    end

    error.field_key.should eq("name")
    error.cause.should be(cause)
    field.draft.should eq("candidate")
    field.rejection.should be_nil
    state.should eq("initial")

    failing = false
    field.accept.should be_true
    field.accept.should be_true

    calls.should eq(2)
    state.should eq("candidate")
  end

  it "preserves the draft and correction feedback when a reset can't read the accessor" do
    state = "initial"
    failing = false
    cause = Exception.new("getter failed")
    getter = -> {
      raise cause if failing
      state
    }
    setter = ->(value : String) {
      state = value
      nil
    }
    field = StorageTestField(String).new("name", "")
    field.bind(Glean::BoundAccessor(String).new(getter, setter))
    field.with_validator(Glean::Validators.not_empty)
    field.draft = ""
    field.accept.should be_false

    failing = true
    error = expect_raises(Glean::AccessorReadError) do
      field.reset_for_run
    end

    error.field_key.should eq("name")
    error.cause.should be(cause)
    field.draft.should eq("")
    field.rejection.not_nil!.message.should eq("input can't be empty") # ameba:disable Lint/NotNil
    field.default_value.should eq("initial")

    failing = false
    state = "changed externally"
    field.reset_for_run

    field.draft.should eq("changed externally")
    field.default_value.should eq("changed externally")
    field.rejection.should be_nil
  end

  it "allows a fresh acceptance after resetting for another run" do
    state = "initial"
    writes = 0
    getter = -> { state }
    setter = ->(value : String) {
      writes += 1
      state = value
      nil
    }
    field = StorageTestField(String).new("name", "")
    field.bind(Glean::BoundAccessor(String).new(getter, setter))

    field.accept.should be_true
    field.accept.should be_true
    writes.should eq(1)

    state = "changed externally"
    field.reset_for_run
    field.draft.should eq("changed externally")

    field.accept.should be_true
    writes.should eq(2)
  end

  it "checks validator settings before running any callbacks" do
    checks = 0
    field = StorageTestField(String).new("name", "")
    field.with_validator do |_val|
      checks += 1
      nil
    end
    field.with_validator(Glean::Validators.min_length(-1))

    expect_raises(ArgumentError, "min length can't be negative") do
      field.accept
    end

    checks.should eq(0)
    field.rejection.should be_nil
  end
end
