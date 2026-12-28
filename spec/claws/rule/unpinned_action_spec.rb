RSpec.describe Claws::Rule::UnpinnedAction do
  before do
    load_detection
  end

  context "with default configuration" do
    it "flags reusable actions with no version" do
      violations = analyze(<<~YAML)
        name: CI

        on: push

        jobs:
          checkout:
            runs-on: ubuntu
            steps:
              - uses: actions/checkout
      YAML

      expect(violations.count).to eq(1)
      expect(violations[0].line).to eq(9)
      expect(violations[0].name).to eq("UnpinnedAction")
    end

    it "flags reusable actions set to main" do
      violations = analyze(<<~YAML)
        name: CI

        on: push

        jobs:
          checkout:
            runs-on: ubuntu
            steps:
              - uses: actions/checkout@main
      YAML

      expect(violations.count).to eq(1)
      expect(violations[0].line).to eq(9)
      expect(violations[0].name).to eq("UnpinnedAction")
    end

    it "flags reusable actions with tags" do
      violations = analyze(<<~YAML)
        name: CI

        on: push

        jobs:
          checkout:
            runs-on: ubuntu
            steps:
              - uses: actions/checkout@v3
      YAML

      expect(violations.count).to eq(1)
      expect(violations[0].line).to eq(9)
      expect(violations[0].name).to eq("UnpinnedAction")
    end

    it "flags reusable actions with a partial sha1 commit hash" do
      violations = analyze(<<~YAML)
        name: CI

        on: push

        jobs:
          checkout:
            runs-on: ubuntu
            steps:
              - uses: actions/checkout@c85c95e
      YAML

      expect(violations.count).to eq(1)
      expect(violations[0].line).to eq(9)
      expect(violations[0].name).to eq("UnpinnedAction")
    end

    it "doesn't flag reusable actions with a full sha1 commit hash" do
      violations = analyze(<<~YAML)
        name: CI

        on: push

        jobs:
          checkout:
            runs-on: ubuntu
            steps:
              - uses: actions/checkout@c85c95e3d7251135ab7dc9ce3241c5835cc595a9
      YAML

      expect(violations.count).to eq(0)
    end

    it "doesn't flag actions from the current repository" do
      violations = analyze(<<~YAML)
        name: CI

        on: push

        jobs:
          checkout:
            runs-on: ubuntu
            steps:
              - uses: ./.github/actions/something-useful.yml
      YAML

      expect(violations.count).to eq(0)
    end

    it "flags reusable workflows with no version" do
      violations = analyze(<<~YAML)
        name: CI

        on: push

        jobs:
          deploy:
            uses: octo-org/workflows/.github/workflows/deploy.yml
      YAML

      expect_rule_violations(violations, name: "UnpinnedAction", lines: [7])
    end

    it "flags reusable workflows set to a branch, tag, or partial sha1 commit hash" do
      violations = analyze(<<~YAML)
        name: CI

        on: push

        jobs:
          branch:
            uses: octo-org/workflows/.github/workflows/deploy.yml@main
          tag:
            uses: octo-org/workflows/.github/workflows/deploy.yml@v1
          partial:
            uses: octo-org/workflows/.github/workflows/deploy.yml@c85c95e
      YAML

      expect_rule_violations(violations, name: "UnpinnedAction", lines: [7, 9, 11])
    end

    it "flags the uses line of a reusable workflow even when it isn't the first key in the job" do
      violations = analyze(<<~YAML)
        name: CI

        on: push

        jobs:
          deploy:
            name: Deploy
            permissions:
              contents: read
            uses: octo-org/workflows/.github/workflows/deploy.yml@main
            with:
              environment: production
            secrets: inherit
      YAML

      expect_rule_violations(violations, name: "UnpinnedAction", lines: [10])
    end

    it "doesn't flag reusable workflows with a full sha1 commit hash" do
      violations = analyze(<<~YAML)
        name: CI

        on: push

        jobs:
          deploy:
            uses: octo-org/workflows/.github/workflows/deploy.yml@c85c95e3d7251135ab7dc9ce3241c5835cc595a9
      YAML

      expect(violations.count).to eq(0)
    end

    it "doesn't flag reusable workflows from the current repository" do
      violations = analyze(<<~YAML)
        name: CI

        on: push

        jobs:
          deploy:
            uses: ./.github/workflows/deploy.yml
      YAML

      expect(violations.count).to eq(0)
    end

    it "flags unpinned reusable workflows and actions in the same workflow" do
      violations = analyze(<<~YAML)
        name: CI

        on: push

        jobs:
          checkout:
            runs-on: ubuntu
            steps:
              - uses: actions/checkout@v3
          deploy:
            needs: checkout
            uses: octo-org/workflows/.github/workflows/deploy.yml@main
      YAML

      expect_rule_violations(violations, name: "UnpinnedAction", lines: [9, 12])
    end

    it "respects an ignore comment placed immediately above a job-level uses key" do
      violations = analyze(<<~YAML)
        name: CI

        on: push

        jobs:
          deploy:
            name: Deploy
            # ignore: UnpinnedAction
            uses: octo-org/workflows/.github/workflows/deploy.yml@main
      YAML

      expect(violations.count).to eq(0)
    end
  end

  context "with a config that allows specific authors" do
    let(:configuration) do
      { "trusted_authors" => ["actions"] }
    end

    before do
      load_detection
    end

    it "doesn't flag an unpinned action from a trusted author" do
      violations = analyze(<<~YAML)
        name: CI

        on: push

        jobs:
          checkout:
            runs-on: ubuntu
            steps:
              - uses: actions/checkout
      YAML

      expect(violations.count).to eq(0)
    end

    it "still flags authors not on the list" do
      violations = analyze(<<~YAML)
        name: CI

        on: push

        jobs:
          checkout:
            runs-on: ubuntu
            steps:
              - uses: maybemalware/maybenot
      YAML

      expect(violations.count).to eq(1)
      expect(violations[0].line).to eq(9)
      expect(violations[0].name).to eq("UnpinnedAction")
    end

    it "doesn't flag an unpinned reusable workflow from a trusted author" do
      violations = analyze(<<~YAML)
        name: CI

        on: push

        jobs:
          deploy:
            uses: actions/reusable-workflows/.github/workflows/deploy.yml@main
      YAML

      expect(violations.count).to eq(0)
    end

    it "still flags reusable workflows from authors not on the list" do
      violations = analyze(<<~YAML)
        name: CI

        on: push

        jobs:
          deploy:
            uses: maybemalware/maybenot/.github/workflows/deploy.yml@main
      YAML

      expect_rule_violations(violations, name: "UnpinnedAction", lines: [7])
    end
  end
end
