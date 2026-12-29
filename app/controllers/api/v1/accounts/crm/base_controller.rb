class Api::V1::Accounts::Crm::BaseController < Api::V1::Accounts::BaseController
  include CrmFunnelAccess

  private

  def funnel
    @funnel ||= visible_funnels.find(params[:funnel_id])
  end

  def authorize_funnel_management
    authorize funnel, :update?
  end

  # Unique integer ids from an array param.
  def id_list_param(key)
    Array(params[key]).map(&:to_i).uniq
  end

  # Makes the funnel links (members or inboxes) match `ids` exactly.
  def replace_funnel_links(links, key, ids)
    funnel.transaction do
      links.where.not(key => ids).destroy_all
      (ids - links.pluck(key)).each { |id| links.create!(key => id) }
    end
  end
end
