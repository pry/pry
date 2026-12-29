# frozen_string_literal: true

describe Pry::REPL do
  describe "sharing a line editor with another console" do
    let(:editor) { Module.new }
    let(:lines) { ['host'] }
    let(:snapshots) { [] }

    before do
      editor.const_set(:HISTORY, lines)
      Pry.config = Pry::Config.new.merge!(
        input: editor, output: StringIO.new, quiet: true, history_save: false
      )
      Pry.history.loader = proc { |&add| add.call("saved\n") }
      Pry.load_history
    end

    def run_session(*commands)
      seen = snapshots
      editor.define_singleton_method(:readline) do
        seen << self::HISTORY.dup
        commands.shift
      end
      Pry::REPL.start({})
    end

    it "loads Pry history without changing the host's history" do
      expect(lines).to eq(['host'])
      expect(Pry.history.to_a).to eq(['saved'])
      expect(Pry.history.session_line_count).to eq(0)
    end

    it "keeps both histories across repeated sessions" do
      run_session('1 + 2', 'exit')
      expect(lines).to eq(['host'])
      lines << 'between sessions'
      run_session('3 + 4', 'exit')

      expect(snapshots.first).to eq(['saved'])
      expect(snapshots[2]).to eq(['saved', '1 + 2', 'exit'])
      expect(snapshots.last).to eq(['saved', '1 + 2', 'exit', '3 + 4'])
      expect(lines).to eq(['host', 'between sessions'])
      expect(Pry.history.session_line_count).to eq(4)
    end

    it "shares the current history with nested sessions" do
      run_session('Pry::REPL.start({})', '42', 'exit', 'exit')
      expect(snapshots.last).to eq(['saved', 'Pry::REPL.start({})', '42', 'exit'])
      expect(lines).to eq(['host'])
    end

    it "clears only Pry's history" do
      run_session('hist --clear', 'exit')
      expect(snapshots.last).to be_empty
      expect(Pry.history.to_a).to eq(['exit'])
      expect(lines).to eq(['host'])
    end

    it "restores the host history if the editor rejects a saved entry" do
      allow(lines).to receive(:<<).and_raise(ArgumentError)
      expect { run_session('exit') }.to raise_error(ArgumentError)
      expect(lines).to eq(['host'])
    end

    it "restores the host history when an exception leaves the session" do
      expect { run_session("raise-up 'oops'") }.to raise_error(RuntimeError, 'oops')
      expect(lines).to eq(['host'])
      expect(Pry.history.to_a).to eq(['saved', "raise-up 'oops'"])
    end
  end

  it "should let you run commands in the middle of multiline expressions" do
    ReplTester.start do
      input  'def a'
      input  '!'
      output(/^Input buffer cleared/)

      input  '5'
      output '=> 5'
    end
  end

  it "should rescue exceptions" do
    ReplTester.start do
      input  'raise "lorum"'
      output(/^RuntimeError: lorum/)

      if defined?(java)
        input 'raise java.lang.Exception.new("foo")'
        output(/Exception: foo/)

        input 'raise java.io.IOException.new("bar")'
        output(/IOException: bar/)
      end
    end
  end

  describe "eval_string and binding_stack" do
    it "shouldn't break if we start a nested REPL" do
      ReplTester.start do
        input  'Pry::REPL.new(pry_instance, :target => 10).start'
        output ''
        prompt(/10.*> $/)

        input  'self'
        output '=> 10'

        input  nil # Ctrl-D
        output ''

        input  'self'
        output '=> main'
      end
    end

    it "shouldn't break if we start a nested instance" do
      ReplTester.start do
        input  'Pry.start(10)'
        output ''
        prompt(/10.*> $/)

        input  'self'
        output '=> 10'

        input  nil # Ctrl-D
        output '=> nil' # return value of Pry session

        input  'self'
        output '=> main'
      end
    end

    it "shouldn't break if we pop bindings in Ruby" do
      ReplTester.start do
        input  'cd 10'
        output ''
        prompt(/10.*> $/)

        input 'pry_instance.binding_stack.pop'
        output(/^=> #<Binding/)
        prompt(/main.*> $/)

        input 'pry_instance.binding_stack.pop'
        output(/^=> #<Binding/)
        assert_exited
      end
    end

    it "should immediately evaluate eval_string after cmd if complete" do
      old_term = ENV.fetch('TERM', nil)
      ENV['TERM'] = 'xterm'

      set = Pry::CommandSet.new do
        import Pry::Commands

        command 'hello!' do
          eval_string.replace('"hello"')
        end
      end

      ReplTester.start(commands: set, auto_indent: true) do
        input  'def x'
        output ''
        prompt(/\*   $/)

        input  'hello!'
        output '=> "hello"'
        prompt(/> $/)
      end
      ENV['TERM'] = old_term
    end
  end

  describe "space prefix" do
    describe "with 1 space" do
      it "it prioritizes variables over commands" do
        expect(pry_eval(' ls = 2+2', ' ls')).to eq(4)
      end
    end

    describe "with more than 1 space" do
      it "prioritizes commands over variables" do
        expect(mock_pry('    ls = 2+2')).to match(/SyntaxError.+unexpected '='/m)
      end
    end
  end

  it "recognizes a complete expression in the input encoding" do
    repl = described_class.new(Pry.new)
    expression = "'ä'".encode(Encoding::ISO_8859_1)
    expect(repl.send(:complete_expression?, expression)).to be(true)
  end

  describe "#piping?" do
    it "returns false when $stdout is a non-IO object" do
      repl = described_class.new(Pry.new, {})
      old_stdout = $stdout
      $stdout = Class.new { def write(*) end }.new
      expect(repl.send(:piping?)).to eq(false)
      $stdout = old_stdout
    end
  end

  describe "autoindent" do
    it "should raise no exception when indented with a tab" do
      skip if Pry::Helpers::Platform.windows?

      old_term = ENV.fetch('TERM', nil)
      ENV['TERM'] = 'xterm'

      ReplTester.start(correct_indent: true, auto_indent: true) do
        output = @pry.config.output
        def output.tty?
          true
        end
        input <<TAB
loop do
	break #note the tab here
end
TAB
        output("do\n  break #note the tab here\nend\n\e\\[1B\e\\[0G=> nil")
      end
      ENV['TERM'] = old_term
    end
  end
end
