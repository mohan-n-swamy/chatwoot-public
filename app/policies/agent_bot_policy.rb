class AgentBotPolicy < ApplicationPolicy
  def index?
    @account_user.administrator? || @account_user.has_permission?('agent_bot_read')
  end

  def update?
    @account_user.administrator? || @account_user.has_permission?('agent_bot_manage')
  end

  def show?
    @account_user.administrator? || @account_user.has_permission?('agent_bot_read')
  end

  def create?
    @account_user.administrator? || @account_user.has_permission?('agent_bot_manage')
  end

  def destroy?
    @account_user.administrator? || @account_user.has_permission?('agent_bot_manage')
  end

  def avatar?
    @account_user.administrator? || @account_user.has_permission?('agent_bot_manage')
  end

  def reset_access_token?
    @account_user.administrator? || @account_user.has_permission?('agent_bot_manage')
  end

  def reset_secret?
    @account_user.administrator? || @account_user.has_permission?('agent_bot_manage')
  end
end
