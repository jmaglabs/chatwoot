# The comments made on the posts of a Facebook page.
class Webhooks::FacebookFeedJob < ApplicationJob
  queue_as :default

  def perform(entry)
    return unless Channel::FacebookPage::READS_COMMENTS

    entry = entry.with_indifferent_access
    changes = entry[:changes].select { |change| change[:field] == 'feed' }
    Channel::FacebookPage.where(page_id: entry[:id]).find_each do |page|
      next unless AccountModules.enabled?(page.account, 'channel_facebook')

      changes.each { |change| Instagram::Comments::WebhookService.new(channel: page, change: change, time: entry[:time]).perform }
    end
  end
end
