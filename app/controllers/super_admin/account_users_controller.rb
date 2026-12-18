class SuperAdmin::AccountUsersController < SuperAdmin::ApplicationController
  # Overwrite any of the RESTful controller actions to implement custom behavior
  # For example, you may want to send an email after a foo is updated.
  #

  # Since account/user page - account user role attribute links to the show page
  # Handle with a redirect to the user show page
  def show
    redirect_to super_admin_user_path(requested_resource.user)
  end

  def create
    link = resource_class.new(resource_params.except(:role))
    authorize_resource(link)
    error = link_error(link)

    if error
      # The link only carries a role that exists, so the form can be rebuilt from these values.
      flash[:account_user_form] = { account_id: link.account_id, user_id: link.user_id, role: link.role, error: error }
    else
      flash[:notice] = linked_notice(link)
    end
    redirect_back(fallback_location: link.account ? [namespace, link.account] : super_admin_accounts_path)
  end

  def destroy
    if requested_resource.destroy
      flash[:notice] = translate_with_resource('destroy.success')
    else
      flash[:error] = requested_resource.errors.full_messages.join('<br/>')
    end
    redirect_back(fallback_location: [namespace, requested_resource.account])
  end

  # Override this method to specify custom lookup behavior.
  # This will be used to set the resource for the `show`, `edit`, and `update`
  # actions.
  #
  # def find_resource(param)
  #   Foo.find_by!(slug: param)
  # end

  # The result of this lookup will be available as `requested_resource`

  # Override this if you have certain roles that require a subset
  # this will be used to set the records shown on the `index` action.
  #
  # def scoped_resource
  #   if current_user.super_admin?
  #     resource_class
  #   else
  #     resource_class.with_less_stuff
  #   end
  # end

  # Override `resource_params` if you want to transform the submitted
  # data before it's persisted. For example, the following would turn all
  # empty values into nil values. It uses other APIs such as `resource_class`
  # and `dashboard`:
  #
  # def resource_params
  #   params.require(resource_class.model_name.param_key).
  #     permit(dashboard.permitted_attributes).
  #     transform_values { |value| value == "" ? nil : value }
  # end

  # See https://administrate-prototype.herokuapp.com/customizing_controller_actions
  # for more information

  # A failed submit of the standalone form comes back with the choices made and the reason.
  def new_resource(params = {})
    attempt = flash[:account_user_form]
    return super unless action_name == 'new' && attempt.is_a?(Hash)

    attempt = attempt.with_indifferent_access
    super(attempt.slice(:account_id, :user_id, :role)).tap do |link|
      link.errors.add(:base, helpers.account_user_error(attempt[:error], link))
    end
  end

  private

  # Notices are rendered as HTML.
  def linked_notice(link)
    t('super_admin.account_users.linked', user: ERB::Util.html_escape(link.user.name), account: ERB::Util.html_escape(link.account.name))
  end

  # Saves the link and returns the key of what went wrong, if anything.
  def link_error(link)
    return :role_invalid unless resource_class.roles.key?(resource_params[:role])

    link.role = resource_params[:role]
    return if link.save

    details = link.errors.details
    return :account_missing if details.key?(:account)
    return :user_missing if details.key?(:user)

    details.key?(:user_id) ? :already_linked : :unknown
  rescue ActiveRecord::RecordNotUnique
    :already_linked
  end
end
