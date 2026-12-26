require "../spec_helper"

class NavigationTestField(T) < Glean::ValueField(T)
end

class SkippableTestField(T) < NavigationTestField(T)
  def skippable? : Bool
    true
  end
end

describe "Field navigation" do
  it "stops on a value-bearing Field by default" do
    field = NavigationTestField.new("name", "")

    field.skippable?.should be_false
  end

  it "allows a concrete Field to override and opt out of navigation" do
    field = SkippableTestField.new("instructions", "")

    field.skippable?.should be_true
  end

  it "identifies which Fields require input in declaration order" do
    first = NavigationTestField.new("first", "")
    instructions = SkippableTestField.new("instructions", "")
    last = NavigationTestField.new("last", "")

    fields = [first, instructions, last] of Glean::Field
    navigable = fields.reject(&.skippable?)

    navigable.map(&.key).should eq(["first", "last"])
  end

  it "preserves a rejected draft while checking navigation participation" do
    checks = 0
    field = NavigationTestField.new("name", "initial")

    field.with_validator do |val|
      checks += 1
      Glean::ValidationError.new("name is required") if val.empty?
    end

    field.draft = ""
    field.accept.should be_false

    field.skippable?.should be_false

    field.draft.should eq("")
    field.rejection.not_nil!.message.should eq("name is required") # ameba:disable Lint/NotNil
    checks.should eq(1)
  end

  it "checks navigation without reading or writing app state" do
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

    field = NavigationTestField.new("name", "")
    field.bind(Glean::BoundAccessor(String).new(getter, setter))

    reads.should eq(1)

    field.draft = "unfinished"
    field.skippable?.should be_false

    field.draft.should eq("unfinished")
    reads.should eq(1)
    writes.should eq(0)
  end
end
