# Reports count only conversation channels by default; channel_scope=email or channel_scope=all changes that.
# See Reports::ChannelScope.
module ReportChannelScoping
  extend ActiveSupport::Concern

  included do
    before_action :set_report_channel_scope
  end

  private

  def set_report_channel_scope
    Current.report_channel_scope = Reports::ChannelScope.normalize(params[:channel_scope])
  end
end
