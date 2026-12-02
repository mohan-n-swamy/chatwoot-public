class PortalPolicy < ApplicationPolicy
  def index?
    @account.users.include?(@user)
  end

  def update?
    @account_user.administrator? || @account_user.has_permission?('knowledge_base_manage')
  end

  def show?
    @account.users.include?(@user)
  end

  def edit?
    @account_user.administrator? || @account_user.has_permission?('knowledge_base_manage')
  end

  def create?
    @account_user.administrator? || @account_user.has_permission?('knowledge_base_manage')
  end

  def destroy?
    @account_user.administrator? || @account_user.has_permission?('knowledge_base_manage')
  end

  def logo?
    @account_user.administrator? || @account_user.has_permission?('knowledge_base_manage')
  end

  def send_instructions?
    @account_user.administrator? || @account_user.has_permission?('knowledge_base_manage')
  end

  def ssl_status?
    @account.users.include?(@user)
  end
end

PortalPolicy.prepend_mod_with('PortalPolicy')
