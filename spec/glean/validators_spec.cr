require "../spec_helper"

describe Glean::ValidationError do
  it "preserves message without trimming it" do
    error = Glean::ValidationError.new("  enter a name  ")

    error.message.should eq("  enter a name  ")
  end
end

describe Glean::Validators do
  describe ".not_empty" do
    it "accepts nonempty input" do
      validator = Glean::Validators.not_empty

      validator.call("Kiff").should be_nil
    end

    it "considers whitespace as not empty and doesn't trim it" do
      validator = Glean::Validators.not_empty

      validator.call(" ").should be_nil
      validator.call("\t").should be_nil
    end

    it "returns correction feedback for empty input" do
      validator = Glean::Validators.not_empty

      rejected = validator.call("")

      rejected.should be_a(Glean::ValidationError)
      rejected.not_nil!.message.should eq("input can't be empty") # ameba:disable Lint/NotNil
    end

    it "accepts corrected input after rejecting empty string" do
      validator = Glean::Validators.not_empty

      validator.call("").should be_a(Glean::ValidationError)
      validator.call("Kiff").should be_nil
    end
  end

  describe ".one_of" do
    it "accepts an allowed value" do
      validator = Glean::Validators.one_of(["yes", "no"])

      validator.call("yes").should be_nil
      validator.call("no").should be_nil
    end

    it "returns corrections for an invalid value" do
      validator = Glean::Validators.one_of(["yes", "no"])

      rejected = validator.call("maybe")

      rejected.should be_a(Glean::ValidationError)
      rejected.not_nil!.message.should eq("invalid option: maybe") # ameba:disable Lint/NotNil
    end

    it "rejects mismatched case and whitespace" do
      validator = Glean::Validators.one_of(["yes", "no"])

      validator.call("YES").should be_a(Glean::ValidationError)
      validator.call("no ").should be_a(Glean::ValidationError)
    end

    it "accepts an empty string when explicitly allowed" do
      validator = Glean::Validators.one_of(["", "not_empty"])
      validator.call("").should be_nil
    end

    it "rejects input when the allowed list is empty" do
      validator = Glean::Validators.one_of([] of String)

      validator.call("").should be_a(Glean::ValidationError)
      validator.call("yup").should be_a(Glean::ValidationError)
    end

    it "keeps its allowed values when the source array changes afterwards" do
      values = ["yes", "no"]
      validator = Glean::Validators.one_of(values)

      values.clear
      values.push("maybe")

      validator.call("yes").should be_nil
      validator.call("no").should be_nil
      validator.call("maybe").should be_a(Glean::ValidationError)
    end

    it "gracefully continues when dupes are in the allowed list" do
      validator = Glean::Validators.one_of(["yes", "yes", "no"])

      validator.call("yes").should be_nil
      validator.call("maybe").should be_a(Glean::ValidationError)
    end
  end

  describe ".min_length" do
    it "accepts input inclusively above the min" do
      validator = Glean::Validators.min_length(2)

      validator.call("ab").should be_nil
      validator.call("abc").should be_nil
    end

    it "accepts empty input when the min is zero" do
      Glean::Validators.min_length(0).call("").should be_nil
    end

    it "rejects input below the min" do
      rejected = Glean::Validators.min_length(2).call("a")

      rejected.not_nil!.message.should eq("input must be at least 2 characters") # ameba:disable Lint/NotNil
    end

    it "reports negative min config-error before checking input" do
      validator = Glean::Validators.min_length(-1)

      validator.config_errors.should eq(["min length must be positive"])

      expect_raises(ArgumentError) { validator.call("") }
    end
  end

  describe ".max_length" do
    it "accepts input inclusively below the max" do
      validator = Glean::Validators.max_length(2)

      validator.call("a").should be_nil
      validator.call("ab").should be_nil
    end

    it "accepts empty input when max is zero" do
      validator = Glean::Validators.max_length(0)

      validator.call("").should be_nil
      validator.call("a").should be_a(Glean::ValidationError)
    end

    it "rejects input above the max" do
      rejected = Glean::Validators.max_length(2).call("abc")

      rejected.not_nil!.message.should eq("input must be less than 2 characters") # ameba:disable Lint/NotNil
    end

    it "reports negative max config-error before checking input" do
      validator = Glean::Validators.max_length(-1)

      validator.config_errors.should eq(["max length must be positive"])

      expect_raises(ArgumentError) { validator.call("") }
    end
  end

  describe ".length" do
    it "inclusevely accepts values between min and max" do
      validator = Glean::Validators.length(1, 3)

      validator.call("a").should be_nil
      validator.call("ab").should be_nil
      validator.call("abc").should be_nil
    end

    it "accepts equal limits" do
      validator = Glean::Validators.length(2, 2)

      validator.call("ab").should be_nil
      validator.call("a").should be_a(Glean::ValidationError)
      validator.call("abc").should be_a(Glean::ValidationError)
    end

    it "supports a zero range" do
      validator = Glean::Validators.length(0, 0)

      validator.call("").should be_nil
      validator.call("a").should be_a(Glean::ValidationError)
    end

    it "rejects input outside the min-max range" do
      validator = Glean::Validators.length(1, 2)

      validator.call("").not_nil!.message.should eq("input must be at least 1 characters")     # ameba:disable Lint/NotNil
      validator.call("abc").not_nil!.message.should eq("input must be less than 2 characters") # ameba:disable Lint/NotNil
    end

    it "reports min > max config-error before checking input" do
      validator = Glean::Validators.length(3, 1)

      validator.config_errors.should eq([
        "min length must be less than max",
      ])

      expect_raises(ArgumentError) { validator.call("ab") }
    end
  end

  describe "grapheme counting" do
    it "counts each fixture as one character" do
      fixtures = [
        "a",
        "e\u0301",
        "界",
        "👍🏽",
        "🇬🇧",
        "👩‍💻",
      ]

      fixtures.each do |text|
        Glean::Validators.min_length(1).call(text).should be_nil
        Glean::Validators.min_length(2).call(text).should be_a(Glean::ValidationError)
        Glean::Validators.max_length(1).call(text).should be_nil
        Glean::Validators.max_length(0).call(text).should be_a(Glean::ValidationError)
        Glean::Validators.length(1, 1).call(text).should be_nil
      end
    end

    it "counts a mixed string across exact boundaries" do
      text = "ae\u0301界👍🏽🇬🇧👩‍💻"

      Glean::Validators.length(6, 6).call(text).should be_nil
      Glean::Validators.min_length(7).call(text).should be_a(Glean::ValidationError)
      Glean::Validators.max_length(5).call(text).should be_a(Glean::ValidationError)
    end
  end
end
