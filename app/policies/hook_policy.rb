class HookPolicy < ApplicationPolicy
  def index?
    @account_user.administrator? || @account_user.has_permission?('webhook_manage')
  end

  def create?
    @account_user.administrator? || @account_user.has_permission?('webhook_manage')
  end

  def update?
    @account_user.administrator? || @account_user.has_permission?('webhook_manage')
  end

  def process_event?
    true
  end

  def destroy?
    @account_user.administrator? || @account_user.has_permission?('webhook_manage')
  end
end
