class CsatSurveyResponsePolicy < ApplicationPolicy
  def index?
    @account_user.administrator? || @account_user.has_permission?('report_read')
  end

  def metrics?
    @account_user.administrator? || @account_user.has_permission?('report_read')
  end

  def download?
    @account_user.administrator? || @account_user.has_permission?('report_read')
  end
end

CsatSurveyResponsePolicy.prepend_mod_with('CsatSurveyResponsePolicy')
