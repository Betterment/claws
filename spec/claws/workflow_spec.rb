RSpec.describe Workflow do
  context "trigger normalizing" do
    it "a hash of triggers remains untouched" do
      workflow = described_class.load(<<~YAML)
        on:
          pull_request:
          push:
            branches: main

        jobs:
          deploy:
            steps:
              - id: merge this pull request
                name: automerge
                uses: "pascalgn/automerge-action@v0.15.5"
      YAML

      expect(workflow.meta["triggers"]).to eq(%w[pull_request push])
    end

    it "an array of triggers remains untouched" do
      workflow = described_class.load(<<~YAML)
        on: [pull_request, pull_request_target]

        jobs:
          deploy:
            steps:
              - id: merge this pull request
                name: automerge
                uses: "pascalgn/automerge-action@v0.15.5"
      YAML

      expect(workflow.meta["triggers"]).to eq(%w[pull_request pull_request_target])
    end

    it "a single string is normalized to an array" do
      workflow = described_class.load(<<~YAML)
        on:
          pull_request

        jobs:
          deploy:
            steps:
              - id: merge this pull request
                name: automerge
                uses: "pascalgn/automerge-action@v0.15.5"
      YAML

      expect(workflow.meta["triggers"]).to eq(["pull_request"])
    end
  end

  context "global env extraction" do
    it "returns the contents of the global environment variable by name" do
      workflow = described_class.load(<<~YAML)
        on:
          pull_request

        env:
          globally_accessible: "very!"

        jobs:
          deploy:
            steps:
              - id: merge this pull request
                name: automerge
                uses: "pascalgn/automerge-action@v0.15.5"
      YAML

      values = { workflow:, job: workflow.jobs["deploy"], step: workflow.jobs["deploy"]["steps"][0] }
      expect(BaseRule.parse_rule('$workflow.env.globally_accessible == "very!"').eval_with(values:)).to eq true
    end

    it "returns null if the global environment variable is not defined" do
      workflow = described_class.load(<<~YAML)
        on:
          pull_request

        env:
          globally_accessible: "very!"

        jobs:
          deploy:
            steps:
              - id: merge this pull request
                name: automerge
                uses: "pascalgn/automerge-action@v0.15.5"
      YAML

      values = { workflow:, job: workflow.jobs["deploy"], step: workflow.jobs["deploy"]["steps"][0] }
      expect(BaseRule.parse_rule("$workflow.env.nonexistent == null").eval_with(values:)).to eq true
    end

    it "returns null if there is no global env block at all" do
      workflow = described_class.load(<<~YAML)
        on:
          pull_request

        jobs:
          deploy:
            steps:
              - id: merge this pull request
                name: automerge
                uses: "pascalgn/automerge-action@v0.15.5"
      YAML

      values = { workflow:, job: workflow.jobs["deploy"], step: workflow.jobs["deploy"]["steps"][0] }
      expect(BaseRule.parse_rule("$workflow.env == null").eval_with(values:)).to eq true
      expect(BaseRule.parse_rule("$workflow.env.nonexistent == null").eval_with(values:)).to eq true
    end
  end

  context "line information" do
    it "can find the line number of various types" do
      workflow = described_class.load(<<~YAML)
        on:
          pull_request

        jobs:
          deploy:
            steps:
              - id: merge this pull request
                name: automerge
                uses: "pascalgn/automerge-action@v0.15.5"
                with:
                  type_string: "string"
                  type_bool: true
                  type_integer: 1
                  type_nil: null
                  type_float: 1.2
      YAML

      values = { workflow:, job: workflow.jobs["deploy"], step: workflow.jobs["deploy"]["steps"][0] }
      expect(BaseRule.parse_rule('$step.with.type_string == "string"').eval_with(values:)).to eq true
      expect(BaseRule.parse_rule("$step.with.type_bool == true").eval_with(values:)).to eq true
      expect(BaseRule.parse_rule("$step.with.type_integer == 1").eval_with(values:)).to eq true
      expect(BaseRule.parse_rule("$step.with.type_nil == nil").eval_with(values:)).to eq true
      expect(BaseRule.parse_rule("$step.with.type_float == 1.2").eval_with(values:)).to eq true
    end

    it "finds the line of a single string trigger that isn't on the first line" do
      workflow = described_class.load(<<~YAML)
        name: Deploy

        on: pull_request

        jobs:
          deploy:
            runs-on: ubuntu-latest
            steps:
              - run: echo deploying
      YAML

      expect(workflow.on).to eq(["pull_request"])
      expect(workflow.on.line).to eq(3)
    end

    it "keeps the line of a key whose dashes were normalized" do
      workflow = described_class.load(<<~YAML)
        run-name: Deploy by ${{ github.actor }}

        on: pull_request

        jobs:
          deploy:
            name: Deploy
            timeout-minutes: 5
            runs-on: ubuntu-latest
            steps:
              - run: echo deploying
      YAML

      line_of = ->(blob, name) { blob.keys.find { |key| key == name }.line }

      expect(line_of.call(workflow, "run_name")).to eq(1)
      expect(line_of.call(workflow.jobs["deploy"], "name")).to eq(7)
      expect(line_of.call(workflow.jobs["deploy"], "timeout_minutes")).to eq(8)
      expect(line_of.call(workflow.jobs["deploy"], "runs_on")).to eq(9)
    end

    it "falls back to the enclosing mapping for keys that can't hold a line" do
      # YAML 1.1 reads a bare `NO` as a boolean, which can't carry line information
      workflow = described_class.load(<<~YAML)
        on: pull_request

        jobs:
          deploy:
            runs-on: ubuntu-latest
            env:
              NO: thanks
              dry-run: "true"
            steps:
              - run: echo deploying
      YAML

      env = workflow.jobs["deploy"]["env"]

      expect(env).to eq("false" => "thanks", "dry_run" => "true")
      expect(env.keys.map(&:line)).to eq([6, 8])
    end
  end

  context "job metadata" do
    it "extracts the reusable workflow a job calls" do
      workflow = described_class.load(<<~YAML)
        on: pull_request

        jobs:
          remote:
            uses: octo-org/workflows/.github/workflows/deploy.yml@v1
          local:
            uses: ./.github/workflows/deploy.yml
          inline:
            runs-on: ubuntu-latest
            steps:
              - run: echo deploying
      YAML

      expect(workflow.jobs["remote"]["meta"][:action]).to eq(
        type: "action",
        name: "octo-org/workflows/.github/workflows/deploy.yml",
        author: "octo-org",
        version: "v1",
        local: false
      )
      expect(workflow.jobs["local"]["meta"][:action]).to include(author: ".", version: nil, local: true)
      expect(workflow.jobs["inline"]["meta"][:action]).to be_nil
    end

    it "ignores malformed non-string or empty job uses values" do
      workflow = described_class.load(<<~YAML)
        on: push

        jobs:
          bool_uses:
            uses: true
          numeric_uses:
            uses: 123
          empty_uses:
            uses: ""
      YAML

      expect(workflow.jobs["bool_uses"]["meta"][:action]).to be_nil
      expect(workflow.jobs["numeric_uses"]["meta"][:action]).to be_nil
      expect(workflow.jobs["empty_uses"]["meta"][:action]).to be_nil
    end
  end

  context "built in function - get_key" do
    it "extracts the key from a map" do
      workflow = described_class.load(<<~YAML)
        on:
          pull_request

        jobs:
          deploy:
            steps:
              - name: checkout
                uses: actions/checkout@v6
                with:
                  key: value
      YAML

      values = { workflow:, job: workflow.jobs["deploy"], step: workflow.jobs["deploy"]["steps"][0] }
      expect(BaseRule.parse_rule('get_key($step.with, "key")').eval_with(values:)).to eq "value"
    end

    it "returns nil if the key isn't found" do
      workflow = described_class.load(<<~YAML)
        on:
          pull_request

        jobs:
          deploy:
            steps:
              - name: checkout
                uses: actions/checkout@v6
                with:
                  key: value
      YAML

      values = { workflow:, job: workflow.jobs["deploy"], step: workflow.jobs["deploy"]["steps"][0] }
      expect(BaseRule.parse_rule('get_key($step.with, "nonexistent")').eval_with(values:)).to eq nil
    end

    it "returns nil if the input map is nil" do
      workflow = described_class.load(<<~YAML)
        on:
          pull_request

        jobs:
          deploy:
            steps:
              - name: checkout
                uses: actions/checkout@v6
      YAML

      values = { workflow:, job: workflow.jobs["deploy"], step: workflow.jobs["deploy"]["steps"][0] }
      expect(BaseRule.parse_rule('get_key($step.with, "nonexistent")').eval_with(values:)).to eq nil
    end
  end
end
