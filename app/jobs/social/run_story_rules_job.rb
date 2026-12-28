# Runs every minute (config/schedule.yml): sends the automatic stories whose time came.
class Social::RunStoryRulesJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    SocialStoryRule.active.joins(:account).merge(Account.active).find_each do |rule|
      Social::Stories::RunRule.new(rule).perform
    rescue StandardError => e
      ChatwootExceptionTracker.new(e, account: rule.account).capture_exception
    end
  end
end
