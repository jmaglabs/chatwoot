# The two forms that add people to an account keep what was typed in the flash when the submit fails.
module SuperAdmin::AccountUsersHelper
  # Values and errors of the last failed submit of this page, or an empty hash.
  def failed_submit(flash_key, page_key, resource)
    attempt = flash[flash_key]
    attempt = attempt.is_a?(Hash) ? attempt.with_indifferent_access : {}
    attempt[page_key].to_i == resource.id ? attempt : {}.with_indifferent_access
  end

  def account_user_error(error, link)
    t("super_admin.account_users.errors.#{error}", user: link.user&.name, account: link.account&.name)
  end

  # Stored values read as labels ("feature_announcement" becomes "Feature Announcement") unless they have a translation.
  def select_option_label(attribute, value)
    return value if attribute.to_sym == :locale
    return value.to_s.titleize if value.blank?

    t("super_admin.options.#{attribute}.#{value.to_s.underscore}", default: value.to_s.titleize)
  end

  def role_options(selected)
    options_for_select(AccountUser.roles.keys.map { |role| [select_option_label(:role, role), role] }, selected)
  end
end
