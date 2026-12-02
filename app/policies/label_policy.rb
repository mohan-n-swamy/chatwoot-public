class LabelPolicy < ApplicationPolicy
  def index?
    @account_user.administrator? || @account_user.has_permission?('label_manage')
  end

  def update?
    @account_user.administrator? || @account_user.has_permission?('label_manage')
  end

  def show?
    @account_user.administrator? || @account_user.has_permission?('label_manage')
  end

  def create?
    @account_user.administrator? || @account_user.has_permission?('label_manage')
  end

  def destroy?
    @account_user.administrator? || @account_user.has_permission?('label_manage')
  end
end
