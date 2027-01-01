module ApiKeysHelper
  def api_skill_prompt(access_level, base_url: request.base_url)
    access_level == "reviewer" ? reviewer_skill_prompt(base_url) : organizer_skill_prompt(base_url)
  end

  private

  def reviewer_skill_prompt(base_url)
    <<~PROMPT
      Create a reusable Codex skill named `idsw-cfp-reviewer` for my IDSW CFP reviewer workflow.

      API base URL: #{base_url}
      Credential: `REVIEWER_API_KEY` in the nearest `.env`. Never display, print, log, or place the key on a command line. A helper may extract only that variable at runtime.

      Build a deterministic helper with these operations:
      - List pending, reviewed, conflicted, or all proposals.
      - Show one proposal with the active rubric.
      - Submit a complete review.

      Use `GET /api/v1/reviewer/proposals`. It returns `rubric` plus `proposals.unreviewed` and `proposals.reviewed`. Treat submitted assignments as reviewed, conflicted assignments as non-actionable, and other unreviewed assignments as pending. The response is already filtered for blind review; never seek speaker identity elsewhere.

      Submit with `POST /api/v1/reviewer/proposals/:proposal_id/rating/submit` and JSON shaped as `{"rating":{"recommendation":"lean_accept","private_notes":"...","committee_comments":"...","scores":{"CRITERION_ID":LEVEL_ID}}}`. Valid recommendations are `accept`, `lean_accept`, `discuss`, `lean_reject`, and `reject`. Validate that scores cover every active criterion and use level IDs from the rubric. Omit committee comments when disabled.

      To revise a submitted review, first call `POST /api/v1/reviewer/proposals/:proposal_id/rating/reopen`, then submit the full updated rating. The skill must show the exact payload and obtain explicit confirmation before each submission, must not retry a rejected submission automatically, and must report the returned rating status. Create the skill under `~/.codex/skills` unless my agent's platform requires another discoverable personal-skill directory. Include concise `SKILL.md` instructions, UI metadata when supported, and the helper script; validate both without calling the live submit endpoint.
    PROMPT
  end

  def organizer_skill_prompt(base_url)
    <<~PROMPT
      Create a reusable Codex skill named `idsw-cfp-organizer` for my IDSW CFP organizer review workflow.

      API base URL: #{base_url}
      Credential: `ORGANIZER_API_KEY` in the nearest `.env`. Never display, print, log, or place the key on a command line. A helper may extract only that variable at runtime.

      Build a deterministic helper with these operations:
      - List proposals pending my review, already reviewed, or all submitted proposals.
      - Show one proposal with the active rubric.
      - Submit a complete organizer review.

      Use `GET /api/v1/organizer/proposals?status=submitted`. It returns `rubric` and `proposals`; each proposal has my `rating` or `null`. Treat only `rating.status == "submitted"` as reviewed. For fair review output, omit speaker identity, co-speakers, organizer-only answers, and supporting links.

      Submit with `POST /api/v1/organizer/proposals/:proposal_id/rating/submit` and JSON shaped as `{"rating":{"recommendation":"lean_accept","private_notes":"...","committee_comments":"...","scores":{"CRITERION_ID":LEVEL_ID}}}`. Valid recommendations are `accept`, `lean_accept`, `discuss`, `lean_reject`, and `reject`. Validate that scores cover every active criterion and use level IDs from the rubric. Omit committee comments when disabled.

      To revise a submitted organizer rating, call `POST /api/v1/organizer/proposals/:proposal_id/rating/submit` with the complete updated rating. The rating keeps its ID and `submitted` status. The skill must show the exact payload and obtain explicit confirmation before each submission, must not retry a rejected submission automatically, and must report the returned rating status. Create the skill under `~/.codex/skills` unless my agent's platform requires another discoverable personal-skill directory. Include concise `SKILL.md` instructions, UI metadata when supported, and the helper script; validate both without calling the live submit endpoint.
    PROMPT
  end
end
