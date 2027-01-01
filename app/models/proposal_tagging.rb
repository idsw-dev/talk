class ProposalTagging < ApplicationRecord
  belongs_to :proposal
  belongs_to :proposal_tag
end
