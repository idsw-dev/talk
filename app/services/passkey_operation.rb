module PasskeyOperation
  module_function

  def add_reviewer(email) = target("add_reviewer", PrivilegedInvitation.digest(email).first(12))
  def remove_reviewer(role) = target("remove_reviewer", role.id)
  def privileged_role(role, email) = target("privileged_role", role, PrivilegedInvitation.digest(email).first(12))
  def remove_role(role) = target("remove_role", role.id)
  def revoke_invitation(invitation) = target("revoke_invitation", invitation.id)
  def revoke_sessions(user) = target("revoke_sessions", user.id)
  def add_passkey = "add_passkey"
  def delete_passkey(passkey) = target("delete_passkey", passkey.id)
  def shortlist(proposal) = target("shortlist", proposal.id)
  def identity_reveal(proposal) = target("identity_reveal", proposal.id)

  def target(*parts)
    parts.join(":")
  end
end
