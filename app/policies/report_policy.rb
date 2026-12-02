class ReportPolicy < ApplicationPolicy
  def index?
    @account_user.administrator? || @account_user.has_permission?('report_read')
  end

  def view?
    @account_user.administrator? || @account_user.has_permission?('report_read')
  end

  def manage?
    @account_user.administrator? || @account_user.has_permission?('report_manage')
  end
end

ReportPolicy.prepend_mod_with('ReportPolicy')
