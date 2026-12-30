# frozen_string_literal: true

require 'rbconfig'
require 'timeout'

RSpec.describe "Terminal mode" do
  before do
    if Pry::Helpers::Platform.windows? || Pry::Helpers::Platform.jruby?
      skip("needs a pseudo-terminal")
    end

    require 'io/console'
    require 'pty'
  end

  def reline?
    Pry::Config.new.input # Loads either Readline or Reline.
    !defined?(Readline) || (defined?(Reline) && Readline == Reline)
  end

  # Runs the code in a pseudo-terminal, yields once Pry waits for input, and
  # returns the output of the process after it exits.
  def run_in_terminal(code)
    pry_dir = File.expand_path(File.join(__FILE__, '../../../lib'))
    env = { 'TERM' => 'xterm', 'PRYRC' => File::NULL, 'NO_COLOR' => '1' }
    options = ['-I', pry_dir, '-r', 'pry', '-e', code]

    PTY.open do |master, slave|
      slave.winsize = [40, 160]
      pid = spawn(
        env, RbConfig.ruby, *options, in: slave, out: slave, err: slave, pgroup: true
      )
      output = +''
      reader = Thread.new do
        loop do
          chunk = master.readpartial(4096)
          output << chunk
          # Reline asks the terminal for the cursor position.
          master.write("\e[1;1R") if chunk.include?("\e[6n")
        end
      end

      begin
        Timeout.timeout(30) do
          sleep 0.05 until output.include?('pry(main)> ')
          yield pid, master, slave, output
          Process.wait(pid)
          pid = nil
        end
      ensure
        reader.kill
        if pid
          Process.kill('KILL', pid)
          Process.wait(pid)
        end
      end
      expect(slave.echo?).to eq(true)
    end
  end

  it "is restored when an INT handler of the program calls exit!" do
    run_in_terminal('trap("INT") { exit!(3) }; binding.pry') do |pid|
      Process.kill('INT', pid)
    end
    expect($CHILD_STATUS.exitstatus).to eq(3)
  end

  it "stays in editing mode when an INT handler of the program returns" do
    code = 'trap("INT") { puts "echo: " + $stdin.echo?.to_s }; binding.pry; exit!(4)'
    run_in_terminal(code) do |pid, master, slave, output|
      Process.kill('INT', pid)
      sleep 0.05 until output.include?('echo: true')
      sleep 0.05 while slave.echo?
      master.write("exit\r")
    end
    expect($CHILD_STATUS.exitstatus).to eq(4)
  end

  it "is restored when INT is not trapped by the program" do
    run_in_terminal('binding.pry; exit!(5)') do |pid, master, slave, output|
      Process.kill('INT', pid)
      sleep 0.05 until output.scan('pry(main)> ').size > 1
      sleep 0.05 while slave.echo?
      master.write("exit\r")
    end
    expect($CHILD_STATUS.exitstatus).to eq(5)
  end

  it "stays in editing mode when an INT handler raises during completion" do
    skip("Reline calls the handler after completion") if reline?

    code = <<-RUBY
      trap("INT") { raise Interrupt }
      Pry.config.completer = Class.new do
        def initialize(*); end

        def call(*)
          Process.kill("INT", $$)
          sleep
        rescue Interrupt
          $stdout.puts "completer echo: " + $stdin.echo?.to_s
          []
        end
      end
      Pry.config.multiline = false
      binding.pry
      exit!(6)
    RUBY
    run_in_terminal(code) do |_, master, _, output|
      master.write("foo\t")
      sleep 0.05 until output.include?('completer echo: ')
      master.write("\u0015exit\r")
      expect(output).to include('completer echo: false')
    end
    expect($CHILD_STATUS.exitstatus).to eq(6)
  end

  it "keeps the INT handler of the program" do
    code = 'trap("INT") { exit!(7) }; binding.pry; Process.kill("INT", $$); sleep'
    run_in_terminal(code) { |_, master| master.write("exit\r") }
    expect($CHILD_STATUS.exitstatus).to eq(7)
  end

  it "keeps the INT handler installed while Pry waits for input" do
    skip("Reline puts the previous handler back itself") if reline?

    code = <<-RUBY
      trap("INT") do
        puts "stopping"
        trap("INT") { exit!(8) }
      end
      binding.pry
      Process.kill("INT", $$)
      sleep
    RUBY
    run_in_terminal(code) do |pid, master, _, output|
      Process.kill('INT', pid)
      sleep 0.05 until output.include?('stopping')
      master.write("exit\r")
    end
    expect($CHILD_STATUS.exitstatus).to eq(8)
  end

  it "reads from another input when stdin is closed" do
    code = <<-RUBY
      $stdin.close
      Pry.start(binding, input: StringIO.new("exit!(9)"))
    RUBY
    run_in_terminal(code) { |_| nil }
    expect($CHILD_STATUS.exitstatus).to eq(9)
  end
end
