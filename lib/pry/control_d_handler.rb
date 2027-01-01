# frozen_string_literal: true

class Pry
  # @api private
  # @since v0.13.0
  module ControlDHandler
    # Deal with the ^D key being pressed. Different behaviour in different
    # cases:
    #   1. In an expression behave like `!` command.
    #   2. At top-level session behave like `exit` command.
    #   3. In a nested session behave like `cd ..`.
    def self.default(pry_instance)
      if !pry_instance.eval_string.empty?
        # Clear input buffer.
        pry_instance.eval_string = ''
      elsif pry_instance.binding_stack.one?
        refresh_results(pry_instance)
        pry_instance.binding_stack.clear
        throw(:breakout)
      else
        # Otherwise, saves current binding stack as old stack and pops last
        # binding out of binding stack (the old stack still has that binding).
        cd_state = Pry::CommandState.default.state_for(Pry::Command::Cd)
        cd_state.old_stack = pry_instance.binding_stack.dup
        pry_instance.binding_stack.pop
      end
    end

    # EOF skips the usual refresh before the next command. Closures such
    # as END blocks can still read the results after the session ends.
    def self.refresh_results(pry_instance)
      return if pry_instance.output_ring.count <= 1 # Only the initial nil.

      custom = pry_instance.extra_sticky_locals
      pry_instance.sticky_locals.slice(:_, :__).each do |name, value|
        next if custom.key?(name) || custom.key?(name.to_s)

        pry_instance.inject_local(name, value, pry_instance.current_binding)
      end
    end
    private_class_method :refresh_results
  end
end
