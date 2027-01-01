class ProposalAnswer < ApplicationRecord
  belongs_to :proposal
  belongs_to :custom_question

  serialize :answer_json, coder: JSON

  validates :custom_question_id, uniqueness: { scope: :proposal_id }
  validates :answer_text, format: URI::DEFAULT_PARSER.make_regexp(%w[http https]), allow_blank: true, if: :url_question?

  def value
    custom_question.question_type == "multi_select" ? Array(answer_json["values"]) : answer_text
  end

  def answered?
    custom_question.question_type == "multi_select" ? Array(answer_json["values"]).reject(&:blank?).any? : answer_text.present?
  end

  private

  def url_question?
    custom_question&.question_type == "url"
  end
end
