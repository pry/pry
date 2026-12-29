# frozen_string_literal: true

describe "Pry::Pager" do
  describe "paging on the configured output" do
    let(:output) { StringIO.new }
    let(:input) { StringIO.new("\nq\nnext command\n") }
    let(:session) { Pry.new(output: output, input: input, pager: true) }

    before do
      allow(Pry::Pager::SystemPager).to receive(:available?).and_return(true)
      allow(Pry::Helpers::Platform).to receive(:jruby?).and_return(false)
    end

    it "keeps page breaks and commands on a separate terminal" do
      allow(output).to receive(:tty?).and_return(true)
      allow(output).to receive(:fileno).and_return(7)
      stream = session.output
      allow(stream).to receive(:height).and_return(5)
      allow(session).to receive(:output).and_return(stream)
      expect(IO).not_to receive(:popen)

      session.pager.page("one\ntwo\nthree\nfour\nfive\n")

      expect(output.string).to include("one\ntwo\n", "three\nfour\n")
      expect(output.string.scan("Press enter").size).to eq(2)
      expect(output.string).not_to include("five")
      expect(input.read).to eq("next command\n")
    end

    it "writes long captures without starting a pager or reading input" do
      text = "a line\n" * 100
      expect(IO).not_to receive(:popen)

      session.pager.page(text)

      expect(output.string).to eq(text)
      expect(input.pos).to eq(0)
    end

    it "still uses an available system pager on standard output" do
      allow(output).to receive(:fileno).and_return(1)
      session.pager.open do |pager|
        expect(pager).to be_a(Pry::Pager::SystemPager)
      end
    end

    it "keeps the built-in pager on JRuby even with a system pager installed" do
      allow(output).to receive(:fileno).and_return(1)
      allow(Pry::Helpers::Platform).to receive(:jruby?).and_return(true)
      session.pager.open do |pager|
        expect(pager).to be_a(Pry::Pager::SimplePager)
      end
    end

    it "honours disabled paging on a separate terminal" do
      allow(output).to receive(:tty?).and_return(true)
      session.config.pager = false
      session.pager.open do |pager|
        expect(pager).to be_an_instance_of(Pry::Pager::NullPager)
      end
    end
  end

  describe "SimplePager" do
    it "stops paging when the terminal input reaches EOF" do
      stream = StringIO.new
      allow(stream).to receive(:height).and_return(4)
      allow(stream).to receive(:width).and_return(80)
      pager = Pry::Pager::SimplePager.new(stream, StringIO.new)

      expect { pager.write("line\n") }.to raise_error(Pry::Pager::StopPaging)
    end

    it "uses the Pry instance's input backend at page breaks" do
      input = Class.new do
        attr_reader :prompts

        def initialize
          @prompts = []
        end

        def readline(prompt)
          @prompts << prompt
          "\n"
        end
      end.new

      output = Class.new do
        def fileno
          1
        end

        def height
          4
        end

        def width
          80
        end

        def print(*)
          nil
        end
      end.new

      config = Struct.new(:pager, :input).new(true, input)
      pry_instance = Struct.new(:config, :output, :input).new(config, output, input)

      Pry.config.input = Object.new
      stub_const("Readline", Module.new)
      allow(Pry::Pager::SystemPager).to receive(:available?).and_return(false)

      Pry::Pager.new(pry_instance).page("one line\n")

      expect(input.prompts).to eq([""])
    end
  end

  describe "PageTracker" do
    before do
      @pt = Pry::Pager::PageTracker.new(10, 10)
    end

    def record_short_line
      @pt.record "012345678\n"
    end

    def record_long_line
      @pt.record "0123456789012\n"
    end

    def record_multiline
      @pt.record "0123456789012\n01\n"
    end

    def record_string_without_newline
      @pt.record "0123456789"
    end

    def record_string_with_color_codes
      @pt.record(Pry::SyntaxHighlighter.highlight('0123456789') + "\n")
    end

    it "records short lines that don't add up to a page" do
      9.times { record_short_line }
      expect(@pt.page?).to equal false
    end

    it "records short lines that do add up to a page" do
      10.times { record_short_line }
      expect(@pt.page?).to equal true
    end

    it "treats a long line as taking up more than one row" do
      4.times { record_long_line }
      expect(@pt.page?).to equal false
      record_long_line
      expect(@pt.page?).to equal true
    end

    it "records a string with an embedded newline" do
      3.times { record_multiline }
      expect(@pt.page?).to equal false
      record_short_line
      expect(@pt.page?).to equal true
    end

    it "doesn't count a line until it ends" do
      12.times { record_string_without_newline }
      expect(@pt.page?).to equal false
      record_short_line
      expect(@pt.page?).to equal true
    end

    it "doesn't count ansi color codes towards length" do
      9.times { record_string_with_color_codes }
      expect(@pt.page?).to equal false
      record_string_with_color_codes
      expect(@pt.page?).to equal true
    end
  end
end
