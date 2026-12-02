class UserPolicy < ApplicationPolicy
  def index?
    @account_user.administrator? || @account_user.has_permission?('account_manage')
  end

  def create?
    @account_user.administrator? || @account_user.has_permission?('account_manage')
  end

  def update?
    @account_user.administrator? || @account_user.has_permission?('account_manage')
  end

  def destroy?
    @account_user.administrator? || @account_user.has_permission?('account_manage')
  end

  def bulk_create?
    @account_user.administrator? || @account_user.has_permission?('account_manage')
  end
end
