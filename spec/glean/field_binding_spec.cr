require "../spec_helper"

class BindingTestField(T) < Glean::ValueField(T)
end

describe "Field accessor binding" do
  it "uses the bound value as the draft, initial value, and default" do
    state = "Finn"
    getter = -> { state }
    setter = ->(value : String) {
      state = value
      nil
    }

    field = BindingTestField(String).new("name", "", explicit_initial: false)

    field.has_initial_value?.should be_false
    field.has_default?.should be_false

    field.bind(Glean::BoundAccessor(String).new(getter, setter))

    field.draft.should eq("Finn")
    field.has_initial_value?.should be_true
    field.has_default?.should be_true
    field.default_value.should eq("Finn")
  end

  it "preserves a bound false value as an explicit default" do
    state = false
    getter = -> { state }
    setter = ->(value : Bool) {
      state = value
      nil
    }

    field = BindingTestField(Bool).new("enabled", true)
    field.bind(Glean::BoundAccessor(Bool).new(getter, setter))

    field.draft.should be_false
    field.has_initial_value?.should be_true
    field.has_default?.should be_true
    field.default_value.should be_false
  end

  it "preserves a bound zero as an explicit default" do
    state = 0
    getter = -> { state }
    setter = ->(value : Int32) {
      state = value
      nil
    }

    field = BindingTestField(Int32).new("count", 10)
    field.bind(Glean::BoundAccessor(Int32).new(getter, setter))

    field.draft.should eq(0)
    field.has_default?.should be_true
    field.default_value.should eq(0)
  end

  it "preserves a bound empty string as an explicit default" do
    state = ""
    getter = -> { state }
    setter = ->(value : String) {
      state = value
      nil
    }

    field = BindingTestField(String).new("name", "initial")
    field.bind(Glean::BoundAccessor(String).new(getter, setter))

    field.draft.should eq("")
    field.has_default?.should be_true
    field.default_value.should eq("")
  end

  it "preserves a bound empty collection as an explicit default" do
    state = [] of String
    getter = -> { state }
    setter = ->(value : Array(String)) {
      state = value
      nil
    }

    field = BindingTestField(Array(String)).new("tags", ["initial"])
    field.bind(Glean::BoundAccessor(Array(String)).new(getter, setter))

    field.draft.should eq([] of String)
    field.has_default?.should be_true
    field.default_value.should eq([] of String)
  end

  it "distinguishes the difference between a bound nil from a missing default" do
    state : String? = nil
    getter = -> { state }
    setter = ->(value : String?) {
      state = value
      nil
    }

    field = BindingTestField(String?).new("nickname", nil, explicit_initial: false)

    field.has_default?.should be_false
    field.default_value.should be_nil

    field.bind(Glean::BoundAccessor(String?).new(getter, setter))

    field.draft.should be_nil
    field.has_initial_value?.should be_true
    field.has_default?.should be_true
    field.default_value.should be_nil
  end

  it "respects disabled default acceptance when binding an accessor" do
    state = "Finn"
    getter = -> { state }
    setter = ->(value : String) {
      state = value
      nil
    }

    field = BindingTestField(String).new("name", "")
    field.with_default_acceptance(false)
    field.bind(Glean::BoundAccessor(String).new(getter, setter))

    field.draft.should eq("Finn")
    field.has_initial_value?.should be_true
    field.has_default?.should be_false
    field.default_value.should be_nil

    field.with_default_acceptance(true)

    field.has_default?.should be_true
    field.default_value.should eq("Finn")
  end

  it "keeps default acceptance disabled across resets" do
    state = "initial"
    getter = -> { state }
    setter = ->(value : String) {
      state = value
      nil
    }

    field = BindingTestField(String).new("name", "")
    field.bind(Glean::BoundAccessor(String).new(getter, setter))
    field.with_default_acceptance(false)

    state = "updated"
    field.reset_for_run

    field.draft.should eq("updated")
    field.has_initial_value?.should be_true
    field.has_default?.should be_false
    field.default_value.should be_nil

    field.with_default_acceptance(true)

    field.default_value.should eq("updated")
  end
end

describe "Field binding failures" do
  it "preserves the original accessor when a replacement getter fails" do
    state = "original"
    getter = -> { state }
    setter = ->(value : String) {
      state = value
      nil
    }

    field = BindingTestField(String).new("name", "")
    field.bind(Glean::BoundAccessor(String).new(getter, setter))
    field.draft = "unfinished"

    cause = Exception.new("replacement getter failed")
    failing = true
    replacement_getter = -> {
      raise cause if failing
      "replacement"
    }
    replacement_setter = ->(_value : String) { nil }
    replacement = Glean::BoundAccessor(String).new(replacement_getter, replacement_setter)

    error = expect_raises(Glean::AccessorReadError) do
      field.bind(replacement)
    end

    error.field_key.should eq("name")
    error.cause.should be(cause)

    field.draft.should eq("unfinished")
    field.default_value.should eq("original")

    field.accept.should be_true
    state.should eq("unfinished")

    failing = false
    field.bind(replacement)

    field.draft.should eq("replacement")
    field.default_value.should eq("replacement")
  end

  it "preserves rejection feedback when binding fails" do
    field = BindingTestField(String).new("name", "initial")
    field.with_validator(Glean::Validators.not_empty)

    field.draft = ""
    field.accept.should be_false

    rejection = field.rejection
    cause = Exception.new("getter failed")
    failing = true
    getter = -> {
      raise cause if failing
      "replacement"
    }
    setter = ->(_value : String) { nil }
    accessor = Glean::BoundAccessor(String).new(getter, setter)

    expect_raises(Glean::AccessorReadError) do
      field.bind(accessor)
    end

    field.draft.should eq("")
    field.rejection.should eq(rejection)
    field.default_value.should eq("initial")

    failing = false
    field.bind(accessor)

    field.draft.should eq("replacement")
    field.rejection.should be_nil
    field.default_value.should eq("replacement")
  end

  it "keeps the last accepted value when a later draft is rejected" do
    state = "initial"
    writes = [] of String
    getter = -> { state }
    setter = ->(value : String) {
      writes << value
      state = value
      nil
    }

    field = BindingTestField(String).new("name", "")
    field.bind(Glean::BoundAccessor(String).new(getter, setter))
    field.with_validator(Glean::Validators.not_empty)

    field.draft = "Finn"
    field.accept.should be_true

    field.draft = ""
    field.accept.should be_false

    field.draft.should eq("")
    field.rejection.should be_a(Glean::ValidationError)
    state.should eq("Finn")
    writes.should eq(["Finn"])

    field.draft = "Jake"
    field.accept.should be_true

    state.should eq("Jake")
    writes.should eq(["Finn", "Jake"])
  end

  it "preserves a successful acceptance when a reset getter fails" do
    state = "initial"
    writes = 0
    checks = 0
    failing = false
    cause = Exception.new("getter failed")

    getter = -> {
      raise cause if failing
      state
    }

    setter = ->(value : String) {
      writes += 1
      state = value
      nil
    }

    field = BindingTestField(String).new("name", "")
    field.bind(Glean::BoundAccessor(String).new(getter, setter))

    field.with_validator do |_value|
      checks += 1
      nil
    end

    field.draft = "Finn"
    field.accept.should be_true

    failing = true

    error = expect_raises(Glean::AccessorReadError) do
      field.reset_for_run
    end

    error.field_key.should eq("name")
    error.cause.should be(cause)

    field.draft.should eq("Finn")
    field.default_value.should eq("initial")
    field.has_initial_value?.should be_true
    field.has_default?.should be_true
    field.rejection.should be_nil

    field.accept.should be_true

    checks.should eq(1)
    writes.should eq(1)
    state.should eq("Finn")

    failing = false
    field.reset_for_run

    field.draft.should eq("Finn")
    field.default_value.should eq("Finn")

    field.accept.should be_true

    checks.should eq(2)
    writes.should eq(2)
  end

  it "preserves a successful acceptance when a replacement getter fails" do
    state = "initial"
    writes = 0
    checks = 0

    getter = -> { state }
    setter = ->(value : String) {
      writes += 1
      state = value
      nil
    }

    field = BindingTestField(String).new("name", "")
    field.bind(Glean::BoundAccessor(String).new(getter, setter))
    field.with_default_acceptance(false)

    field.with_validator do |_value|
      checks += 1
      nil
    end

    field.draft = "Finn"
    field.accept.should be_true

    failing = true
    cause = Exception.new("replacement getter failed")

    replacement_getter = -> {
      raise cause if failing
      "replacement"
    }

    replacement_setter = ->(_value : String) { nil }

    replacement = Glean::BoundAccessor(String).new(
      replacement_getter,
      replacement_setter
    )

    error = expect_raises(Glean::AccessorReadError) do
      field.bind(replacement)
    end

    error.field_key.should eq("name")
    error.cause.should be(cause)

    field.draft.should eq("Finn")
    field.has_initial_value?.should be_true
    field.has_default?.should be_false
    field.default_value.should be_nil
    field.rejection.should be_nil

    field.accept.should be_true

    checks.should eq(1)
    writes.should eq(1)

    field.with_default_acceptance(true)
    field.default_value.should eq("initial")

    field.draft = "Jake"
    field.accept.should be_true

    state.should eq("Jake")
    writes.should eq(2)
    checks.should eq(2)

    failing = false
    field.bind(replacement)

    field.draft.should eq("replacement")
    field.default_value.should eq("replacement")
  end
end
