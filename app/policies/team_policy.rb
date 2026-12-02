class TeamPolicy < ApplicationPolicy
  def index?
    @account_user.administrator? || @account_user.has_permission?('team_read')
  end

  def update?
    @account_user.administrator? || @account_user.has_permission?('team_manage')
  end

  def show?
    @account_user.administrator? || @account_user.has_permission?('team_read')
  end

  def create?
    @account_user.administrator? || @account_user.has_permission?('team_manage')
  end

  def destroy?
    @account_user.administrator? || @account_user.has_permission?('team_manage')
  end
end
