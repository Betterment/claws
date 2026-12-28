RSpec.describe Claws::Rule::CommandInjection do
  before do
    load_detection
  end

  context "with default configuration" do
    it "flags a step that contains a command injection vulnerability" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          workflow_dispatch:
            inputs:
              name:
                description: 'Who I should say hello to?'
                required: true

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Checkout
                uses: actions/checkout@v1
              - name: Greet
                run: ./scripts/greet.sh "${{ github.event.inputs.name }}"
      YAML

      expect(violations.count).to eq(1)
      expect(violations[0].line).to eq(17)
      expect(violations[0].name).to eq("CommandInjection")
    end

    it "flags a step with github expression without spaces" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          workflow_dispatch:
            inputs:
              name:
                description: 'Who I should say hello to?'
                required: true

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Checkout
                uses: actions/checkout@v1
              - name: Greet
                run: ./scripts/greet.sh "${{join(github.event.inputs.name)}}"
      YAML

      expect(violations.count).to eq(1)
    end

    it "doesn't flag a step if it executes a command safely" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          workflow_dispatch:
            inputs:
              name:
                description: 'Who I should say hello to?'
                required: true

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Checkout
                uses: actions/checkout@v1
              - name: Greet
                run: ./scripts/greet.sh "$NAME"
                env:
                  NAME: ${{ github.event.inputs.name }}
      YAML

      expect(violations.count).to eq(0)
    end

    it "doesn't flag non-inputs usages of github.event" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          workflow_dispatch:
            inputs:
              name:
                description: 'Who I should say hello to?'
                required: true

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Checkout
                uses: actions/checkout@v1
              - name: Greet
                run: ./scripts/greet.sh "${{ github.event_name }}"
      YAML

      expect(violations.count).to eq(0)
    end

    it "flags an expression containing a lone closing brace" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          issues:

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Greet
                run: echo "${{ format('Title - {0}', github.event.issue.title) }}"
      YAML

      expect(violations.count).to eq(1)
    end

    it "flags an expression in the middle of a multiline script" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          issues:

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Greet
                run: |
                  echo "starting"
                  echo "${{ github.event.issue.title }}"
                  echo "done"
      YAML

      expect(violations.count).to eq(1)
    end

    it "doesn't flag template syntax that isn't a github expression" do
      # gh-aw lock files render prompts with handlebars-style {{#if}} blocks;
      # the runner never expands these, so they can't inject into the shell
      violations = analyze(<<~YAML)
        name: CI Fixer

        on:
          pull_request:
            types:
              - labeled

        jobs:
          activation:
            runs-on: ubuntu-latest
            steps:
              - name: Create prompt
                env:
                  GH_AW_EXPR_463A214A: ${{ github.event.pull_request.number }}
                run: |
                  cat << 'GH_AW_PROMPT_EOF'
                  {{#if github.event.pull_request.number || (github.aw.context.item_type == 'pull_request' && github.aw.context.item_number)}}
                  - **pull-request-number**: #__GH_AW_EXPR_463A214A__
                  {{/if}}
                  GH_AW_PROMPT_EOF
      YAML

      expect(violations.count).to eq(0)
    end

    it "doesn't flag text between two unrelated expressions" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          push:

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Greet
                run: echo "${{ matrix.os }}" > inputs.txt && echo "${{ matrix.version }}"
      YAML

      expect(violations.count).to eq(0)
    end

    it "flags a step that interpolates the pull request's branch name" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          pull_request_target:

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Checkout
                uses: actions/checkout@v1
              - name: Greet
                run: echo "Thanks for ${{ github.head_ref }}"
      YAML

      expect_rule_violations(violations, name: "CommandInjection", lines: [13])
    end

    it "flags the branch name without spaces or inside a larger expression" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          pull_request_target:

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Greet
                run: echo "${{github.head_ref}}"
              - name: Greet with a fallback
                run: echo "${{ github.head_ref || github.ref_name }}"
              - name: Greet with a format
                run: echo "${{ format('Branch - {0}', github.head_ref) }}"
      YAML

      expect_rule_violations(violations, name: "CommandInjection", lines: [11, 13, 15])
    end

    it "doesn't flag names that merely start with github.head_ref" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          pull_request_target:

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Greet
                run: echo "${{ github.head_ref_name }}"
      YAML

      expect(violations.count).to eq(0)
    end

    it "doesn't flag refs that an attacker doesn't control" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          pull_request_target:

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Greet
                run: echo "${{ github.base_ref }} ${{ github.sha }}"
      YAML

      expect(violations.count).to eq(0)
    end

    it "doesn't flag the branch name when it's passed through the environment" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          pull_request_target:

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Greet
                env:
                  BRANCH: ${{ github.head_ref }}
                run: echo "Thanks for $BRANCH"
      YAML

      expect(violations.count).to eq(0)
    end

    it "doesn't flag the branch name outside of a github expression" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          pull_request_target:

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Greet
                run: echo "{{ github.head_ref }}"
              - name: Greet between expressions
                run: echo "${{ matrix.os }}" > github.head_ref && echo "${{ matrix.version }}"
      YAML

      expect(violations.count).to eq(0)
    end
  end

  context "with actions/github-script" do
    it "flags a multiline script that interpolates user input" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          issues:

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Greet
                uses: actions/github-script@60a0d83039c74a4aee543508d2ffcb1c3799cdea
                with:
                  github-token: ${{ secrets.GITHUB_TOKEN }}
                  script: |
                    const title = "${{ github.event.issue.title }}"
                    console.log(`Thanks for opening ${title}`)
      YAML

      expect_rule_violations(violations, name: "CommandInjection", lines: [14])
    end

    it "flags every kind of untrusted expression" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          pull_request_target:
          workflow_dispatch:
            inputs:
              name:
                description: 'Who I should say hello to?'

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - uses: actions/github-script@v7
                with:
                  script: console.log("${{ github.event.pull_request.title }}")
              - uses: actions/github-script@v7
                with:
                  script: console.log("${{ inputs.name }}")
              - uses: actions/github-script@v7
                with:
                  script: console.log("${{ github.head_ref }}")
      YAML

      expect_rule_violations(violations, name: "CommandInjection", lines: [16, 19, 22])
    end

    it "flags run and script steps independently" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          issues:

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Greet from the shell
                run: echo "${{ github.event.issue.title }}"
              - name: Greet from javascript
                uses: actions/github-script@v7
                with:
                  script: console.log("${{ github.event.issue.title }}")
      YAML

      expect_rule_violations(violations, name: "CommandInjection", lines: [11, 15])
    end

    it "doesn't flag a script that reads user input from the context or environment" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          issues:

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Greet
                uses: actions/github-script@v7
                env:
                  TITLE: ${{ github.event.issue.title }}
                with:
                  script: |
                    console.log(context.payload.issue.title)
                    console.log(process.env.TITLE)
      YAML

      expect(violations.count).to eq(0)
    end

    it "doesn't flag script text that isn't inside a github expression" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          workflow_dispatch:

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Greet
                uses: actions/github-script@v7
                with:
                  script: |
                    const os = "${{ matrix.os }}"; const name = context.payload.inputs.name; const sha = "${{ github.sha }}"
                    console.log(`{{ github.event.sender.login }} ${os} ${name} ${sha}`)
      YAML

      expect(violations.count).to eq(0)
    end

    it "doesn't flag user input passed to other inputs" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          workflow_dispatch:
            inputs:
              retries:
                description: 'How many times should I try?'

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Greet
                uses: actions/github-script@v7
                with:
                  retries: ${{ inputs.retries }}
                  script: console.log("hello")
      YAML

      expect(violations.count).to eq(0)
    end

    it "doesn't flag a step without a script" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          issues:

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - uses: actions/github-script@v7
              - uses: actions/github-script@v7
                with:
      YAML

      expect(violations.count).to eq(0)
    end

    it "doesn't flag the inputs of other actions" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          pull_request_target:

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Checkout
                uses: actions/checkout@v1
                with:
                  ref: ${{ github.head_ref }}
      YAML

      expect(violations.count).to eq(0)
    end

    it "respects an ignore comment placed immediately above script" do
      violations = analyze(<<~YAML)
        name: Greeting

        on:
          issues:

        jobs:
          greet:
            runs-on: ubuntu-latest
            steps:
              - name: Greet
                uses: actions/github-script@v7
                with:
                  # ignore: CommandInjection
                  script: console.log("${{ github.event.issue.title }}")
      YAML

      expect(violations.count).to eq(0)
    end
  end
end
