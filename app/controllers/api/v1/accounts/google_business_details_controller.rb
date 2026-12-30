# Name, contacts and hours of a profile, read on Google every time. Administrators only.
#
# GET   .../google_business_profiles/:google_business_profile_id/details -> GoogleBusiness::ProfileInfo#payload
# PATCH .../details { version:, changes: { only what changed } } -> 204. Google may take some time to show it, or look at it first
class Api::V1::Accounts::GoogleBusinessDetailsController < Api::V1::Accounts::BaseController
  include GoogleBusinessProfileCall

  def show
    render json: info.payload
  end

  def update
    raise GoogleBusiness::Error, :profile_changed if info.version != params[:version]

    changes = GoogleBusiness::ProfileChanges.new(changed_values, now: info, today: today)
    location = changes.location
    if changes.fields.any?
      change_on_google(*changes.fields, unconfirmed: :profile_unconfirmed) do
        google.update_location(@google_profile.location_name, location, mask: changes.mask)
      end
    end
    head :no_content
  end

  private

  def info
    @info ||= GoogleBusiness::ProfileInfo.new(google.location(@google_profile.location_name), today: today)
  end

  # permit drops what is not a row, and an empty list would erase the hours on Google.
  def changed_values
    changes = params.fetch(:changes, {})
    lists = changes.values_at(:hours, :special_hours).compact
    raise GoogleBusiness::Error, :hours_invalid unless lists.all? { |list| list.is_a?(Array) && list.all?(ActionController::Parameters) }

    changes.permit(:title, :website, :description, :status, phones: [], hours: [:day, :opens, :closes],
                                                            special_hours: [:date, :closed, :opens, :closes])
  end
end
