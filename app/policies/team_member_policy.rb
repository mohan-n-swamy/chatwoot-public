class TeamMemberPolicy < ApplicationPolicy
  def index?
    @account_user.administrator? || @account_user.has_permission?('team_manage')
  end

  def create?
    @account_user.administrator? || @account_user.has_permission?('team_manage')
  end

  def destroy?
    @account_user.administrator? || @account_user.has_permission?('team_manage')
  end

  def update?
    @account_user.administrator? || @account_user.has_permission?('team_manage')
  end
end
