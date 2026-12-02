class ContactPolicy < ApplicationPolicy
  def index?
    @account_user.administrator? || @account_user.has_permission?('contact_read')
  end

  def active?
    @account_user.administrator? || @account_user.has_permission?('contact_read')
  end

  def import?
    @account_user.administrator? || @account_user.has_permission?('contact_manage')
  end

  def export?
    @account_user.administrator? || @account_user.has_permission?('contact_manage')
  end

  def search?
    @account_user.administrator? || @account_user.has_permission?('contact_read')
  end

  def filter?
    @account_user.administrator? || @account_user.has_permission?('contact_read')
  end

  def update?
    @account_user.administrator? || @account_user.has_permission?('contact_write')
  end

  def contactable_inboxes?
    @account_user.administrator? || @account_user.has_permission?('contact_read')
  end

  def destroy_custom_attributes?
    @account_user.administrator? || @account_user.has_permission?('contact_write')
  end

  def show?
    @account_user.administrator? || @account_user.has_permission?('contact_read')
  end

  def create?
    @account_user.administrator? || @account_user.has_permission?('contact_write')
  end

  def avatar?
    @account_user.administrator? || @account_user.has_permission?('contact_write')
  end

  def destroy?
    @account_user.administrator? || @account_user.has_permission?('contact_manage')
  end
end

ContactPolicy.prepend_mod_with('ContactPolicy')
