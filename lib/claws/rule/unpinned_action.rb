module Claws
  module Rule
    class UnpinnedAction < BaseRule
      description <<~DESC
        All reusable actions and workflows must be pinned to a full sha1 commit hash.

        For more information:
        https://github.com/betterment/claws/blob/main/README.md#unpinnedaction
      DESC

      def self.unpinned_expression(target)
        %(
          $#{target}.meta.action != null &&
          (
            $#{target}.meta.action.version == null ||
            !($#{target}.meta.action.version =~ "^[a-fA-F0-9]{40}$")
          ) &&
          !contains($data.trusted_authors, $#{target}.meta.action.author) &&
          !$#{target}.meta.action.local
        )
      end

      on_step unpinned_expression("step"), highlight: "uses"

      # jobs can call reusable workflows from other repositories, which can change underneath us just like actions
      on_job unpinned_expression("job"), highlight: "uses"

      def data
        {
          "trusted_authors": configuration.fetch("trusted_authors", [])
        }
      end
    end
  end
end
