# frozen_string_literal: true

describe "find-method" do
  MyKlass = Class.new do
    def self.make_tea
      new
    end

    def hello
      "timothy"
    end

    def goodbye
      "jenny"
    end

    def tea_tim?
      "timothy"
    end

    def tea_time?
      "polly"
    end
  end

  FindMethodMixin = Module.new do
    def greeting
      "welcome"
    end
  end

  let(:extended) { MyKlass.new.extend(FindMethodMixin) }

  describe "find matching methods by name regex (-n option)" do
    it "searches top-level constants from the main object" do
      expect(pry_eval(TOPLEVEL_BINDING, "find-method sqrt")).to include(
        "Integer.sqrt", "Math.sqrt"
      )
    end

    it "finds class methods when searching an extended instance" do
      expect(pry_eval(binding, "find-method make_tea extended")).to include(
        "MyKlass.make_tea"
      )
    end

    it "should find a method by regex" do
      expect(pry_eval(binding, "find-method hell MyKlass")).to match(
        /MyKlass.*?hello/m
      )
    end

    it "finds methods added to an instance with extend" do
      expect(pry_eval(binding, "find-method greeting extended")).to include(
        "FindMethodMixin#greeting"
      )
    end

    it "should NOT match a method that does not match the regex" do
      expect(pry_eval(binding, "find-method hell MyKlass")).not_to match(
        /MyKlass.*?goodbye/m
      )
    end
  end

  describe "find matching methods by content regex (-c option)" do
    it "should find a method by regex" do
      expect(pry_eval(binding, "find-method -c timothy MyKlass")).to match(
        /MyKlass.*?hello/m
      )
    end

    it "searches the source of methods added with extend on the current object" do
      expect(pry_eval(extended, "find-method -c welcome")).to include(
        "FindMethodMixin#greeting"
      )
    end

    it "should NOT match a method that does not match the regex" do
      expect(pry_eval(binding, "find-method timothy MyKlass")).not_to match(
        /MyKlass.*?goodbye/m
      )
    end
  end

  it "should work with badly behaved constants" do
    MyKlass::Z = BasicObject.new
    MyKlass::X = Object.new

    def (MyKlass::X).hash
      raise "mooo"
    end

    expect(pry_eval(binding, "find-method -c timothy MyKlass")).to match(
      /MyKlass.*?hello/m
    )
  end

  it "should escape regexes correctly" do
    good = /tea_time\?/
    bad  = /tea_tim\?/
    expect(pry_eval(binding, 'find-method tea_time? MyKlass')).to match(good)
    expect(pry_eval(binding, 'find-method tea_time? MyKlass')).to match(good)
    expect(pry_eval(binding, 'find-method tea_time\? MyKlass')).not_to match(bad)
    expect(pry_eval(binding, 'find-method tea_time\? MyKlass')).to match(good)
  end
end
