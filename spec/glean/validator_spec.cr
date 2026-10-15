require "../spec_helper"

describe Glean::Validator do
  it "returns callback result" do
    validator = Glean::Validator(Int32).new do |value|
      Glean::ValidationError.new("must be positive") if value <= 0
    end
    validator.call(1).should be_nil
    validator.call(0).not_nil!.message.should eq("must be positive") # ameba:disable Lint/NotNil
  end

  it "doesn't call the callback during initialization" do
    calls = 0
    validator = Glean::Validator(String).new do |_value|
      calls += 1
      nil
    end

    calls.should eq(0)
    validator.call("input").should be_nil
  end

  it "keeps internal config-error messages isolated from caller arrays" do
    messages = ["invalid setting"]
    validator = Glean::Validator(String).new(messages) { |_values| nil }

    messages.clear
    returned = validator.config_errors
    returned.clear

    validator.config_errors.should eq(["invalid setting"])
  end

  it "refuses to check input when its settings are invalid" do
    calls = 0
    validator = Glean::Validator(String).new(["invalid setting"]) do |_value|
      calls += 1
      nil
    end

    expect_raises(ArgumentError, "invalid setting") do
      validator.call("input")
    end

    calls.should eq(0)
  end

  it "passes unexpected exceptions through to the caller" do
    cause = Exception.new("validator failed")
    failing = true
    validator = Glean::Validator(String).new do |_value|
      raise cause if failing
      nil
    end

    error = expect_raises(Exception, "validator failed") do
      validator.call("input")
    end

    error.should be(cause)

    failing = false
    validator.call("input").should be_nil
  end
end
