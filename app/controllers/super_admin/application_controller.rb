# All Administrate controllers inherit from this
# `Administrate::ApplicationController`, making it the ideal place to put
# authentication logic or other before_actions.
#
# If you want to add pagination or other controller-level concerns,
# you're free to overwrite the RESTful controller actions.
class SuperAdmin::ApplicationController < Administrate::ApplicationController
  MAX_PAGE_NUMBER = 1_000_000

  include ActionView::Helpers::TagHelper
  include ActionView::Context
  include SwitchLocale

  helper SuperAdmin::NavigationHelper, SuperAdmin::NewAccountModulesHelper, SuperAdmin::CommandBarHelper, SuperAdmin::UiHelper,
         SuperAdmin::AccountUsersHelper, SuperAdmin::WhatsappServiceWindowsHelper, SuperAdmin::GoogleSettingsHelper
  helper_method :render_vue_component
  # authenticiation done via devise : SuperAdmin Model
  around_action :use_installation_locale
  before_action :authenticate_super_admin!
  before_action :reject_invalid_page

  # Override this value to specify the number of elements to display at a time
  # on index pages. Defaults to 20.
  # def records_per_page
  #   params[:per_page] || 20
  # end

  def order
    @order ||= Administrate::Order.new(
      params.fetch(resource_name, {}).fetch(:order, 'id'),
      params.fetch(resource_name, {}).fetch(:direction, 'desc')
    )
  end

  private

  def reject_invalid_page
    page = params[:page]
    return if page.blank?

    number = Integer(page.to_s, exception: false)
    return if number&.positive? && number <= MAX_PAGE_NUMBER

    head :unprocessable_content
  end

  def use_installation_locale(&)
    set_locale(ENV.fetch('DEFAULT_LOCALE', nil), &)
  end

  def render_vue_component(component_name, props = {})
    html_options = {
      id: 'app',
      data: {
        component_name: component_name,
        props: props.to_json
      }
    }
    content_tag(:div, '', html_options)
  end

  def invalid_action_perfomed
    # rubocop:disable Rails/I18nLocaleTexts
    flash[:error] = 'Invalid action performed'
    # rubocop:enable Rails/I18nLocaleTexts
    redirect_back(fallback_location: root_path)
  end
end
