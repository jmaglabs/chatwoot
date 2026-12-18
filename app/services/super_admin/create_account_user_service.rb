# Creates a person and their link to an account in one transaction, for the account page of Super Admin.
# The person starts confirmed, so signing in does not depend on an email being delivered. A person who
# already exists is never changed: `existing_user` is set and the page offers to link them instead.
class SuperAdmin::CreateAccountUserService
  attr_reader :user, :existing_user, :errors

  pattr_initialize [:account!, :name!, :email!, :password!, :role!]

  def perform
    @errors = []
    @existing_user = User.from_email(email)
    return false if existing_user

    @user = User.new(name: name, email: email, password: password)
    user.skip_confirmation!
    @errors = validation_errors
    return false if errors.any?

    ActiveRecord::Base.transaction do
      user.save!
      account.account_users.create!(user: user, role: role)
    end
    true
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid
    # The same email was created after the lookup: by the time of the insert, or of the validation in `save!`.
    @existing_user = User.from_email(email) || raise
    false
  end

  private

  def validation_errors
    user.valid?
    details = user.errors.details.except(:uid)
    [
      name_error(details.delete(:name)),
      email_error(details.delete(:email)),
      (:password_invalid if details.delete(:password)),
      (:role_invalid unless AccountUser.roles.key?(role)),
      (:unknown if details.any?)
    ].compact
  end

  def name_error(details)
    return if details.blank?

    name.blank? ? :name_blank : :name_too_long
  end

  def email_error(details)
    return if details.blank?

    email.blank? ? :email_blank : :email_invalid
  end
end
