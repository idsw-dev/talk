module Api
  module V1
    class RubricSerializer
      def initialize(rubric)
        @rubric = rubric
      end

      def as_json(*)
        return nil unless rubric

        {
          id: rubric.id,
          name: rubric.name,
          committee_comments_enabled: rubric.committee_comments_enabled?,
          criteria: rubric.rubric_criteria.where(active: true).map do |criterion|
            { id: criterion.id, name: criterion.name, description: criterion.description }
          end,
          levels: rubric.rubric_levels.map do |level|
            { id: level.id, label: level.label, score: level.score, description: level.description }
          end
        }
      end

      private

      attr_reader :rubric
    end
  end
end
