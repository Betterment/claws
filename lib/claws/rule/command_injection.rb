module Claws
  module Rule
    class CommandInjection < BaseRule
      description <<~DESC
        This step executes commands with user input which may allow an attacker to execute code in the context of this step, exposing source code or credentials. Consider moving user input into an environment variable instead of directly placing it into the shell command or script.

        For more information:
        https://github.com/betterment/claws/blob/main/README.md#commandinjection
      DESC

      # only ${{ }} is expanded by the runner; bare {{ }} (e.g. gh-aw prompt templates) is literal text.
      # (?:(?!\}\}).)* keeps the match inside a single expression while still allowing a lone } like format('{0}', ...)
      # github.head_ref is the name of a pull request's source branch, so it's as attacker controlled as github.event.
      # \b keeps it from matching longer names that merely start with head_ref
      UNTRUSTED_EXPRESSION = '\$\{\{(?:(?!\}\}).)*(?:(?:github\.event|inputs)\.|github\.head_ref\b)'.freeze

      on_step %($step.run =~ "#{UNTRUSTED_EXPRESSION}"), highlight: "run"

      # actions/github-script evaluates its script input as javascript, so expanding
      # an expression into it is the same bug with a different interpreter
      on_step %(
        $step.meta.action.name == "actions/github-script" &&
        $step.with.script =~ "#{UNTRUSTED_EXPRESSION}"
      ), highlight: "with.script"
    end
  end
end
