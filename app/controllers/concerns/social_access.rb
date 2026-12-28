# Who manages the social networks ("Publicações" and "Biblioteca"): administrators and the roles that allow it.
module SocialAccess
  extend ActiveSupport::Concern
  include SocialInboxes

  included do
    before_action -> { require_permission!('social_manage') }

    rescue_from Instagram::GraphClient::Error do |error|
      render json: { error: error.message, code: error.kind }, status: :unprocessable_entity
    end
  end
end
