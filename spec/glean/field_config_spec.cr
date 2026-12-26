require "../spec_helper"

class ConfigTestField(T) < Glean::ValueField(String)
end

class InvalidConfigTestField(T) < ConfigTestField(T)
  def config_errors : Array(String)
    errors = super
    errors << "invalid field setting"
    errors
  end
end

describe "Field config errors" do
  it "returns an empty array when there are no validators configured" do
    field = ConfigTestField.new("name", "")

    field.config_errors.should be_empty
  end

  it "returns an empty array when all validator settings are valid" do
    field = ConfigTestField.new("name", "")

    field.with_validator(Glean::Validators.not_empty)
    field.with_validator(Glean::Validators.min_length(1))
    field.with_validator(Glean::Validators.max_length(10))

    field.config_errors.should be_empty
  end

  it "reports invalid settings first before checking input" do
    field = ConfigTestField.new("name", "initial")
    field.with_validator(Glean::Validators.min_length(-1))

    field.config_errors.should eq([
      "min length can't be negative",
    ])

    field.draft.should eq("initial")
    field.rejection.should be_nil
  end

  it "collects errors from every validator in declaration order" do
    field = ConfigTestField.new("name", "")

    field.with_validator(Glean::Validators.max_length(-1))
    field.with_validator(Glean::Validators.not_empty)
    field.with_validator(Glean::Validators.min_length(-1))
    field.with_validator(Glean::Validators.length(10, 5))

    field.config_errors.should eq([
      "max length can't be negative",
      "min length can't be negative",
      "min length can't exceed max",
    ])
  end

  it "preserves multiple errors from a single validator" do
    field = ConfigTestField.new("name", "")
    field.with_validator(Glean::Validators.length(-1, -2))

    field.config_errors.should eq([
      "min length can't be negative",
      "max length can't be negative",
      "min length can't exceed max",
    ])
  end

  it "returns a separate array each time" do
    field = ConfigTestField.new("name", "")
    field.with_validator(Glean::Validators.min_length(-1))

    errors = field.config_errors
    errors.clear
    errors << "unrelated error"

    field.config_errors.should eq([
      "min length can't be negative",
    ])
  end

  it "doesn't invoke validators when collecting config errors" do
    checks = 0
    field = ConfigTestField.new("name", "")

    field.with_validator do |_val|
      checks += 1
      nil
    end

    field.with_validator(Glean::Validators.min_length(-1))

    field.config_errors.size.should eq(1)
    checks.should eq(0)
  end

  it "doesn't read or write app state when collecting errors" do
    reads = 0
    writes = 0

    getter = -> {
      reads += 1
      "initial"
    }

    setter = ->(_val : String) {
      writes += 1
      nil
    }

    field = ConfigTestField.new("name", "")
    field.bind(Glean::BoundAccessor(String).new(getter, setter))
    field.with_validator(Glean::Validators.min_length(-1))

    reads.should eq(1)

    field.config_errors.size.should eq(1)

    reads.should eq(1)
    writes.should eq(0)
  end

  it "preserves existing rejection feedback when checking config" do
    field = ConfigTestField.new("name", "")
    field.with_validator(Glean::Validators.not_empty)

    field.accept.should be_false
    rejection = field.rejection

    field.config_errors.should be_empty

    field.rejection.should eq(rejection)
    field.draft.should eq("")
  end

  it "includes errors supplied by a concrete Field" do
    field = InvalidConfigTestField.new("name", "")
    field.with_validator(Glean::Validators.min_length(-1))

    field.config_errors.should eq([
      "min length can't be negative",
      "invalid field setting",
    ])
  end

  it "respect when a concrete Field reports invalid settings" do
    field = InvalidConfigTestField.new("name", "initial")

    field.draft = "candidate"

    expect_raises(ArgumentError, "invalid field setting") do
      field.accept
    end

    field.draft.should eq("candidate")
    field.rejection.should be_nil

    field.reset_for_run
    field.draft.should eq("initial")
  end
end
