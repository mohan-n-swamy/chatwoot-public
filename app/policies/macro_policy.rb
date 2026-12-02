class MacroPolicy < ApplicationPolicy
  def index?
    @account_user.administrator? || @account_user.has_permission?('macro_read')
  end

  def create?
    @account_user.administrator? || @account_user.has_permission?('macro_manage')
  end

  def show?
    @account_user.administrator? || (@account_user.has_permission?('macro_read') && (@record.global? || author?))
  end

  def update?
    return @account_user.administrator? if @record.global?

    author? && (@account_user.administrator? || @account_user.has_permission?('macro_manage'))
  end

  def destroy?
    return @account_user.administrator? if @record.global?

    author? && (@account_user.administrator? || @account_user.has_permission?('macro_manage'))
  end

  def execute?
    @account_user.administrator? || (@account_user.has_permission?('macro_read') && (@record.global? || author?))
  end

  private

  def author?
    @record.created_by == @account_user.user
  end
end
