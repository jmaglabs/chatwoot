require 'rails_helper'

# Made-up profiles, posts, comments, reviews and ads: nothing here calls Meta or Google.
RSpec.describe Social::Overview do
  let(:account) { create(:account, reporting_timezone: 'America/Sao_Paulo') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:instagram) do
    create(:channel_instagram, account: account, auth_type: 'unified_login', instagram_id: 'ig-1', provider_name: 'minhaloja', expires_at: nil).inbox
  end
  let(:page) do
    create(:channel_facebook_page, account: account, page_id: 'page-1', provider_name: 'Loja Azul', inbox: create(:inbox, account: account)).inbox
  end
  let(:zone) { ActiveSupport::TimeZone['America/Sao_Paulo'] }

  before do
    stub_request(:post, %r{graph.facebook.com/.*/subscribed_apps}).to_return_json(body: { success: true })
    # Friday, noon in São Paulo.
    travel_to Time.zone.parse('2026-12-18T15:00:00Z')
  end

  # A time of the account: at('12-10 09:15').
  def at(text)
    zone.parse("2026-#{text}")
  end

  def overview(days: nil, user: admin, inboxes: account.inboxes)
    described_class.new(account: account, account_user: user.account_users.find_by(account: account), inboxes: inboxes, days: days).perform
  end

  def pair(value, previous)
    { value: value, previous: previous }
  end

  def day(list, date)
    list.find { |item| item[:date] == date }.except(:date)
  end

  describe 'the period' do
    it 'is the last 30 days of the account, today included, with the same number of days right before' do
      expect(overview[:period]).to eq(days: 30, from: '2026-11-19', to: '2026-12-18', previous_from: '2026-10-20', previous_to: '2026-11-18',
                                      time_zone: 'America/Sao_Paulo')
    end

    it 'may be 7 or 90 days, and anything else is 30' do
      expect(overview(days: '7')[:period]).to include(days: 7, from: '2026-12-12', previous_from: '2026-12-05', previous_to: '2026-12-11')
      expect(overview(days: 90)[:period]).to include(days: 90, from: '2026-09-20', previous_from: '2026-06-22', previous_to: '2026-09-19')
      expect(overview(days: '365')[:period]).to include(days: 30)
      expect(overview(days: 'x')[:period]).to include(days: 30)
    end

    it 'follows the day of the account, not the one of the server' do
      travel_to Time.zone.parse('2026-12-19T01:00:00Z')

      expect(overview(days: 7)[:period]).to include(from: '2026-12-12', to: '2026-12-18')
    end

    it 'keeps each comment on its day when the clocks of the account change' do
      account.update!(reporting_timezone: 'America/New_York')
      new_york = ActiveSupport::TimeZone['America/New_York']
      # There the clocks went one hour forward on Sunday, 2027-03-14: a day of 23 hours, the first of these 7.
      travel_to new_york.parse('2027-03-20 12:00')
      post = create(:instagram_post, inbox: instagram)
      ['03-13 23:30', '03-14 00:30', '03-14 23:30', '03-15 00:30'].each do |time|
        create(:instagram_comment, instagram_post: post, commented_at: new_york.parse("2027-#{time}"))
      end

      result = overview(days: 7)

      expect(result[:period]).to include(from: '2027-03-14', to: '2027-03-20', previous_from: '2027-03-07', previous_to: '2027-03-13')
      expect(result[:comments]).to include(received: pair(3, 1), hours: [[0, 0, 1], [0, 23, 1], [1, 0, 1]])
      expect(result[:comments][:daily].first(2)).to eq([{ date: '2027-03-14', received: 2, answered: 0 },
                                                        { date: '2027-03-15', received: 1, answered: 0 }])
    end
  end

  describe 'without anything connected' do
    it 'has no block, and tells an administrator what could be connected' do
      result = overview

      expect(result.slice(:comments, :posts, :publications, :automations, :reviews, :ads).values).to all(be_nil)
      expect(result).to include(connections: [], missing: %w[instagram facebook ads])
    end

    it 'offers Google only where the installation has its login' do
      allow(GlobalConfigService).to receive(:load).and_call_original
      %w[GOOGLE_OAUTH_CLIENT_ID GOOGLE_OAUTH_CLIENT_SECRET].each { |key| allow(GlobalConfigService).to receive(:load).with(key, nil).and_return('x') }

      expect(overview[:missing]).to eq(%w[instagram facebook google ads])
    end

    it 'does not offer the network whose module is off' do
      account.disable_features!('channel_facebook', 'crm_ads')

      expect(overview[:missing]).to eq(%w[instagram])
    end
  end

  describe 'the comments' do
    let(:post) { create(:instagram_post, inbox: instagram, posted_at: at('12-01 10:00')) }
    let(:page_post) { create(:instagram_post, inbox: page, posted_at: at('12-05 18:00')) }
    let(:automation) { create(:instagram_comment_automation, inbox: instagram) }

    def comment(time, on: post, answered: nil, **)
      create(:instagram_comment, instagram_post: on, commented_at: at(time), answered_at: answered && at(answered), **)
    end

    def run(comment, **)
      InstagramCommentAutomationRun.create!(account: account, automation: automation, instagram_comment: comment, person_external_id: 'person-1', **)
    end

    def comments(**)
      overview(**)[:comments]
    end

    it 'counts what waits right now, whatever the period, per inbox too' do
      instagram.update!(name: 'Loja no Instagram')
      page.update!(name: 'Conversas da página')
      comment('10-01 08:00')
      comment('12-12 08:00', on: page_post)
      comment('12-12 09:00', ai_note: 'price', ai_tried_at: at('12-12 09:01'))
      run(comment('12-13 09:00'), needs_approval: true, ai_reply: 'Temos sim!')
      run(comment('12-13 10:00'), finished_at: at('12-13 10:01'), error_code: 'ai_unsure')
      # Out: answered, hidden, deleted and the ones of the profile.
      comment('12-14 09:00', answered: '12-14 09:30')
      comment('12-14 10:00', hidden: true)
      comment('12-14 11:00', deleted_at: at('12-14 12:00'))
      comment('12-14 12:00', from_me: true)

      expect(comments(days: 7)).to include(
        awaiting: 5, for_team: 2, to_approve: 1,
        inboxes: [{ id: page.id, awaiting: 1, for_team: 0, to_approve: 0 }, { id: instagram.id, awaiting: 4, for_team: 2, to_approve: 1 }]
      )
    end

    it 'counts the received and the answered ones of the period and of the one before, with the median time to answer' do
      comment('12-10 09:15', answered: '12-10 09:45')
      comment('12-10 21:05', answered: '12-10 21:06')
      comment('12-11 09:40', answered: '12-11 10:40')
      comment('12-11 14:00', on: page_post, answered: '12-11 14:10')
      comment('12-12 08:00', on: page_post)
      # The last minutes of the day before the period, in the time of the account: already the 19th in UTC.
      comment('11-18 23:30', answered: '11-19 00:30')
      comment('10-01 08:00')
      comment('12-14 10:00', hidden: true)
      comment('12-14 11:00', deleted_at: at('12-14 12:00'))
      comment('12-14 12:00', from_me: true)

      expect(comments).to include(received: pair(5, 1), answered: pair(4, 1), response_seconds: pair(1200, 3600),
                                  by_network: { 'instagram' => 3, 'facebook' => 2 })
    end

    it 'has no time to answer while nothing was answered' do
      comment('12-12 08:00')

      expect(comments).to include(received: pair(1, 0), answered: pair(0, 0), response_seconds: pair(nil, nil),
                                  answered_by: { team: 0, automation: 0, ai: 0 })
    end

    it 'tells who answered: an automation, the AI or the team' do
      comment('12-10 09:15', answered: '12-10 09:45')
      run(comment('12-10 21:05', answered: '12-10 21:06'), direct_sent_at: at('12-10 21:06'), finished_at: at('12-10 21:06'))
      run(comment('12-10 21:10', answered: '12-10 21:11'), public_replied_at: at('12-10 21:11'), finished_at: at('12-10 21:11'))
      run(comment('12-11 09:40', answered: '12-11 10:40'), ai_reply: 'Temos sim!', public_replied_at: at('12-11 10:40'),
                                                           finished_at: at('12-11 10:40'))
      # "Responder todos com IA" keeps no run.
      comment('12-11 14:00', on: page_post, answered: '12-11 14:10', ai_tried_at: at('12-11 14:09'))
      # The AI left it, and a person answered.
      comment('12-11 15:00', answered: '12-11 16:00', ai_tried_at: at('12-11 15:01'), ai_note: 'price')
      run(comment('12-11 17:00', answered: '12-11 18:00'), finished_at: at('12-11 17:01'), error_code: 'ai_unsure')
      # Not answered yet: of nobody.
      run(comment('12-12 08:00'), needs_approval: true, ai_reply: 'Temos sim!')

      expect(comments).to include(answered: pair(7, 0), answered_by: { team: 3, automation: 2, ai: 2 })
    end

    it 'gives the days of the period one by one, in the time of the account' do
      comment('12-10 09:15', answered: '12-10 09:45')
      comment('12-10 23:50', on: page_post)
      comment('12-11 00:10', answered: '12-11 00:20')
      comment('11-18 23:30')

      daily = comments[:daily]

      expect(daily.size).to eq(30)
      expect(daily.first).to eq(date: '2026-11-19', received: 0, answered: 0)
      expect(day(daily, '2026-12-10')).to eq(received: 2, answered: 1)
      expect(day(daily, '2026-12-11')).to eq(received: 1, answered: 1)
      expect(daily.last).to eq(date: '2026-12-18', received: 0, answered: 0)
    end

    it 'tells the days of the week and the hours the public comments, in the time of the account' do
      comment('12-10 09:15')
      comment('12-10 09:50', on: page_post)
      comment('12-10 21:05')
      comment('12-13 00:10')
      comment('11-18 23:30')

      # Sunday is 0: the 10th was a Thursday and the 13th a Sunday.
      expect(comments[:hours]).to eq([[0, 0, 1], [4, 9, 2], [4, 21, 1]])
    end

    it 'leaves out the comments of the inboxes of another account, with what their automations left' do
      other = create(:channel_instagram, auth_type: 'unified_login', instagram_id: 'ig-2').inbox
      theirs = create(:instagram_comment_automation, inbox: other)
      [{ needs_approval: true, ai_reply: 'Temos sim!' }, { finished_at: at('12-10 09:20'), error_code: 'ai_unsure' }].each do |state|
        waiting = create(:instagram_comment, instagram_post: create(:instagram_post, inbox: other), commented_at: at('12-10 09:15'))
        theirs.runs.create!(account: other.account, instagram_comment: waiting, person_external_id: 'person-2', **state)
      end
      comment('12-10 09:15')

      expect(comments).to include(awaiting: 1, for_team: 0, to_approve: 0, received: pair(1, 0))
    end

    it 'does not count as left to the team what the AI still writes, until it takes too long' do
      comment('12-18 11:50', ai_note: InstagramComment::AI_WORKING, ai_tried_at: at('12-18 11:55'))
      comment('12-18 11:00', ai_note: InstagramComment::AI_WORKING, ai_tried_at: at('12-18 11:05'))

      expect(comments).to include(awaiting: 2, for_team: 1)
    end
  end

  describe 'the posts' do
    def posted(time, on: instagram, **)
      create(:instagram_post, inbox: on, posted_at: at(time), **)
    end

    def posts(**)
      overview(**)[:posts]
    end

    it 'counts the posts of the period and their likes and comments, with the period before' do
      posted('12-01 10:00', like_count: 40, comments_count: 6)
      posted('12-05 18:00', like_count: 10, comments_count: 1)
      posted('12-06 18:00', on: page, like_count: nil, comments_count: 3)
      posted('11-18 23:30', like_count: 7, comments_count: 2)
      posted('10-01 10:00', like_count: 100, comments_count: 100)
      create(:instagram_post, inbox: instagram, posted_at: nil, like_count: 9)

      expect(posts).to include(published: pair(3, 1), likes: pair(50, 7), comments: pair(10, 2), likes_known: 2)
    end

    it 'is all zeros without posts in the period' do
      instagram

      expect(posts).to eq(published: pair(0, 0), likes: pair(0, 0), comments: pair(0, 0), likes_known: 0, top: [],
                          daily: (Date.new(2026, 11, 19)..Date.new(2026, 12, 18)).map { |date| { date: date.iso8601, instagram: 0 } })
    end

    it 'gives the posts of each day per network' do
      posted('12-01 10:00')
      posted('12-01 23:50')
      posted('12-01 12:00', on: page)
      posted('12-02 00:10', on: page)

      daily = posts[:daily]

      expect(day(daily, '2026-12-01')).to eq(instagram: 2, facebook: 1)
      expect(day(daily, '2026-12-02')).to eq(instagram: 0, facebook: 1)
      expect(day(daily, '2026-12-03')).to eq(instagram: 0, facebook: 0)
    end

    it 'lists the posts of the period with the most likes and comments' do
      best = posted('12-01 10:00', like_count: 40, comments_count: 6, caption: 'a' * 200, permalink: 'https://example.com/p/1',
                                   thumbnail_url: 'https://example.com/1.jpg')
      second = posted('12-06 18:00', on: page, like_count: nil, comments_count: 30, caption: nil)
      third = posted('12-05 18:00', like_count: 10, comments_count: 1)
      posted('12-07 18:00', like_count: 0, comments_count: 0)
      posted('11-10 10:00', like_count: 900, comments_count: 90)

      top = posts[:top]

      expect(top.pluck(:id, :network)).to eq([[best.id, 'instagram'], [second.id, 'facebook'], [third.id, 'instagram']])
      expect(top.first).to include(inbox_id: instagram.id, caption: "#{'a' * 157}...", permalink: 'https://example.com/p/1',
                                   thumbnail_url: 'https://example.com/1.jpg', posted_at: at('12-01 10:00').to_i, like_count: 40,
                                   comments_count: 6)
      expect(top.second).to include(caption: '', like_count: nil, comments_count: 30)
    end

    it 'lists five at most' do
      6.times { |number| posted("12-0#{number + 1} 10:00", like_count: number + 1) }

      expect(posts[:top].pluck(:like_count)).to eq([6, 5, 4, 3, 2])
    end
  end

  describe 'what was made here' do
    let(:google) { create(:google_business_profile, account: account) }

    def publication(status, *traits, at: nil, inboxes: [instagram], **)
      create(:social_publication, *traits, account: account, status: status, scheduled_at: at && at(at), inboxes: inboxes, **)
    end

    def published(time, ...)
      publication('published', ...).tap { |item| item.targets.each { |target| target.update!(status: 'published', published_at: at(time)) } }
    end

    def publications(**)
      overview(**)[:publications]
    end

    it 'only tells there is nothing yet, before the first one' do
      instagram

      expect(publications).to eq(
        any: false, next: [], files: 0, story_rules: { total: 0, active: 0 }, made: { posts: pair(0, 0), stories: pair(0, 0) },
        waiting: { posts: { scheduled: 0, drafts: 0, failed: 0 }, stories: { scheduled: 0, drafts: 0, failed: 0 } }
      )
    end

    it 'counts what waits, the posts apart from the stories' do
      publication('scheduled', at: '12-20 10:00')
      publication('publishing')
      publication('draft')
      publication('failed')
      publication('failed')
      publication('scheduled', :story, at: '12-19 09:00')
      publication('failed', :story)
      published('12-10 10:00')

      expect(publications).to include(any: true, waiting: { posts: { scheduled: 2, drafts: 1, failed: 2 },
                                                            stories: { scheduled: 1, drafts: 0, failed: 1 } })
    end

    it 'lists the next three to go out, the one going out now first' do
      later = publication('scheduled', at: '12-21 10:00', caption: 'b' * 200)
      story = publication('scheduled', :story, at: '12-19 09:00', inboxes: [instagram, page])
      now = publication('publishing')
      publication('scheduled', at: '12-25 10:00')
      publication('draft', at: '12-18 18:00')

      upcoming = publications[:next]

      expect(upcoming.pluck(:id)).to eq([now.id, story.id, later.id])
      expect(upcoming.second).to eq(id: story.id, kind: 'story', caption: '', status: 'scheduled', scheduled_at: at('12-19 09:00').to_i,
                                    published_at: nil, networks: %w[instagram facebook])
      expect(upcoming.last).to include(caption: "#{'b' * 157}...", networks: %w[instagram])
    end

    it 'counts the posts and the stories that went out in the period, once each, whatever the networks' do
      published('12-10 10:00', inboxes: [instagram, page])
      published('12-11 10:00', google_profiles: [google])
      published('12-12 10:00', :story)
      published('11-18 23:30', :story)
      published('11-10 10:00')
      published('10-01 10:00')
      # One network went out and the other failed.
      half = publication('failed', inboxes: [instagram, page])
      half.targets.first.update!(status: 'published', published_at: at('12-13 10:00'))

      expect(publications[:made]).to eq(posts: pair(3, 1), stories: pair(1, 1))
    end

    it 'counts a post once, on the day its first network went out, when the other one went out later' do
      # The period starts on 11-19: one network before it and the other after a new try, already inside it.
      across = published('11-17 10:00', inboxes: [instagram, page])
      across.targets.last.update!(published_at: at('11-20 10:00'))
      # The first network went out before the two periods.
      old = published('10-15 10:00', inboxes: [instagram, page])
      old.targets.last.update!(published_at: at('10-21 10:00'))
      late = published('12-01 10:00', :story, inboxes: [instagram, page])
      late.targets.last.update!(published_at: at('12-05 10:00'))

      expect(publications[:made]).to eq(posts: pair(0, 1), stories: pair(1, 0))
    end

    it 'counts the automatic stories and the files of the library' do
      photo = create(:social_media_file, account: account)
      create(:social_story_rule, account: account, file: photo, inboxes: [instagram])
      create(:social_story_rule, account: account, file: photo, inboxes: [instagram, page], active: false)
      create(:social_media_file, account: account)
      create(:social_media_file)

      expect(publications).to include(story_rules: { total: 2, active: 1 }, files: 2)
      # Only the automatic stories whose networks are all of the person.
      expect(publications(inboxes: account.inboxes.where(id: instagram.id))).to include(story_rules: { total: 1, active: 1 })
    end
  end

  describe 'the automations' do
    let(:post) { create(:instagram_post, inbox: instagram) }
    let(:automation) { create(:instagram_comment_automation, inbox: instagram, name: 'Quero o link') }

    def run(time, rule: automation, **)
      comment = create(:instagram_comment, instagram_post: post, commented_at: at(time))
      InstagramCommentAutomationRun.create!(account: account, automation: rule, instagram_comment: comment, person_external_id: 'person-1',
                                            created_at: at(time), **)
    end

    it 'only tells there is none yet, before the first one' do
      instagram

      expect(overview[:automations]).to eq(total: 0, active: 0)
    end

    it 'counts what the automations did in the period and in the one before' do
      conversation = create(:conversation, account: account, inbox: instagram)
      run('12-10 09:00', direct_sent_at: at('12-10 09:01'), public_replied_at: at('12-10 09:01'), finished_at: at('12-10 09:01'),
                         conversation: conversation)
      run('12-10 10:00', direct_sent_at: at('12-10 10:01'), finished_at: at('12-10 10:01'))
      run('12-11 10:00', finished_at: at('12-11 10:01'), error_code: 'direct_refused')
      run('12-11 11:00', finished_at: at('12-11 11:01'), error_code: 'ai_unsure')
      run('12-11 12:00')
      run('11-18 23:30', public_replied_at: at('11-18 23:31'), finished_at: at('11-18 23:31'))
      run('10-01 10:00', direct_sent_at: at('10-01 10:01'))
      create(:instagram_comment_automation, inbox: instagram, enabled_at: nil)

      expect(overview[:automations]).to include(total: 2, active: 1, runs: pair(5, 1), directs: pair(2, 0), public_replies: pair(1, 1),
                                                conversations: pair(1, 0), failed: pair(1, 0))
    end

    it 'lists the ones that took the most comments in the period' do
      other = create(:instagram_comment_automation, inbox: instagram, name: 'Preço')
      create(:instagram_comment_automation, inbox: instagram, name: 'Parada')
      run('12-10 09:00')
      2.times { |number| run("12-11 1#{number}:00", rule: other) }
      run('11-10 09:00')

      expect(overview[:automations][:top]).to eq([{ id: other.id, name: 'Preço', runs: 2 }, { id: automation.id, name: 'Quero o link', runs: 1 }])
    end
  end

  describe 'the reviews of Google' do
    let(:profile) { create(:google_business_profile, account: account, title: 'Loja Centro', average_rating: 4.5, total_review_count: 100) }

    def review(time, on: profile, replied: nil, **)
      create(:google_business_review, google_business_profile: on, reviewed_at: at(time),
                                      **(replied ? { reply_text: 'Obrigado!', replied_at: at(replied), reply_state: 'approved' } : {}), **)
    end

    def reviews(**)
      overview(**)[:reviews]
    end

    it 'is the only block of an account that has only Google' do
      review('12-10 09:00')

      result = overview

      expect(result.slice(:comments, :posts, :automations, :ads).values).to all(be_nil)
      expect(result[:reviews]).to include(awaiting: 1)
      expect(result[:publications]).to include(any: false)
      expect(result[:connections]).to eq([{ kind: 'google', id: profile.id, name: 'Loja Centro', label: 'Google (Loja Centro)',
                                            network: 'google', state: 'ok' }])
    end

    it 'counts what waits right now, whatever the period' do
      review('10-01 09:00', rating: 2)
      review('12-10 09:00', rating: 3)
      review('12-11 09:00', rating: 5)
      # Google refused the answer: it waits again.
      review('12-12 09:00', rating: 4, replied: '12-12 10:00', reply_state: 'rejected')
      review('12-13 09:00', rating: 1, replied: '12-13 10:00')
      create(:google_business_review_suggestion, google_business_review: review('12-14 09:00'))
      create(:google_business_review_suggestion, google_business_review: review('12-14 10:00'), status: 'published')

      expect(reviews(days: 7)).to include(awaiting: 6, negative_awaiting: 2, suggested: 1)
    end

    it 'counts the reviews of the period and of the one before, with the average and the median time to answer' do
      review('12-10 09:00', rating: 5, replied: '12-10 10:00')
      review('12-11 09:00', rating: 4, replied: '12-11 12:00')
      review('12-12 09:00', rating: 1)
      review('12-13 09:00', rating: 3, replied: '12-13 09:30', reply_state: 'rejected')
      review('11-18 23:30', rating: 2, replied: '11-19 00:00')
      review('10-01 09:00', rating: 1)

      expect(reviews).to include(new: pair(4, 1), replied: pair(2, 1), average: pair(3.25, 2.0), response_seconds: pair(7200, 1800),
                                 by_rating: { 1 => 1, 2 => 0, 3 => 1, 4 => 1, 5 => 1 })
    end

    it 'has no average nor time to answer without reviews in the period' do
      profile

      expect(reviews).to include(awaiting: 0, negative_awaiting: 0, suggested: 0, new: pair(0, 0), replied: pair(0, 0), average: pair(nil, nil),
                                 response_seconds: pair(nil, nil), by_rating: { 1 => 0, 2 => 0, 3 => 0, 4 => 0, 5 => 0 }, latest: [])
    end

    it 'leaves out of the time to answer a reply older than its review, which was written again' do
      review('12-10 09:00', replied: '12-09 09:00')

      expect(reviews).to include(replied: pair(1, 0), response_seconds: pair(nil, nil))
    end

    it 'gives the rating Google tells of the profiles, weighted by their reviews' do
      profile
      create(:google_business_profile, account: account, title: 'Loja Norte', average_rating: 3.0, total_review_count: 300)
      create(:google_business_profile, account: account, title: 'Loja Nova', average_rating: nil, total_review_count: nil)

      expect(reviews).to include(rating: 3.38, total: 400)
    end

    it 'has no rating while Google told none' do
      create(:google_business_profile, account: account, average_rating: nil, total_review_count: 0)

      expect(reviews).to include(rating: nil, total: 0)
    end

    it 'lists the three newest, with a part of a long text' do
      review('12-10 09:00', rating: 5)
      newest = review('12-14 09:00', rating: 2, comment: 'c' * 300, reviewer_name: 'Pessoa A')
      replied = review('12-13 09:00', rating: 4, replied: '12-13 10:00', comment: nil)
      third = review('12-12 09:00')
      review('12-11 09:00')

      latest = reviews[:latest]

      expect(latest.pluck(:id)).to eq([newest.id, replied.id, third.id])
      expect(latest.first).to eq(id: newest.id, rating: 2, reviewer_name: 'Pessoa A', profile_id: profile.id, profile: 'Loja Centro',
                                 comment: "#{'c' * 217}...", reviewed_at: at('12-14 09:00').to_i, replied: false)
      expect(latest.second).to include(comment: '', replied: true)
    end

    it 'leaves out the profile its login no longer reaches, and says it asks to be connected again' do
      lost = create(:google_business_profile, account: account, title: 'Loja Antiga', lost_at: 1.day.ago, average_rating: 1.0,
                                              total_review_count: 50)
      review('12-10 09:00', on: lost)
      review('12-11 09:00')

      result = overview

      expect(result[:reviews]).to include(awaiting: 1, new: pair(1, 0), rating: 4.5, total: 100)
      expect(result[:connections].pluck(:name, :state)).to eq([['Loja Antiga', 'reconnect'], ['Loja Centro', 'ok']])
    end

    it 'has no block when no profile is reached' do
      create(:google_business_profile, account: account, lost_at: 1.day.ago)

      expect(reviews).to be_nil
    end

    it 'says a profile asks to be connected again when its login stopped' do
      profile.google_business_connection.update!(token_status: 'invalid')

      expect(overview[:connections].sole).to include(kind: 'google', state: 'reconnect')
    end

    it 'leaves out the reviews of another account' do
      create(:google_business_review, reviewed_at: at('12-10 09:00'))
      review('12-10 09:00')

      expect(reviews).to include(awaiting: 1, new: pair(1, 0))
    end
  end

  describe 'the ads' do
    let(:ad_account) { create(:crm_ad_account, account: account, name: 'Conta A') }

    def click(ad_id, time)
      ad = CrmAd.find_or_create_by!(account: account, source_id: ad_id) do |item|
        item.assign_attributes(headline: "Anúncio #{ad_id}", first_seen_at: at(time), last_seen_at: at(time))
      end
      ad.clicks.create!(account: account, clicked_at: at(time))
    end

    def spend(ad_id, amount, date, **)
      create(:crm_ad_spend, ad_account: ad_account, external_ad_id: ad_id, spend: amount, date: Date.parse("2026-#{date}"), **)
    end

    def ads(**)
      overview(**)[:ads]
    end

    it 'has no block without an ad account nor a conversation from an ad' do
      click('101', '10-01 10:00')

      expect(ads).to be_nil
    end

    it 'counts the conversations that came from an ad even without an ad account' do
      click('101', '12-10 10:00')
      click('101', '12-10 23:50')
      click('102', '12-11 00:10')
      click('101', '11-18 23:30')

      result = ads

      expect(result.except(:daily)).to eq(conversations: pair(3, 1), connected: false)
      expect(day(result[:daily], '2026-12-10')).to eq(conversations: 2, spend: 0)
      expect(day(result[:daily], '2026-12-11')).to eq(conversations: 1, spend: 0)
      expect(result[:daily].size).to eq(30)
    end

    it 'stays while only the period before had conversations' do
      click('101', '11-10 10:00')

      expect(ads).to include(conversations: pair(0, 1), connected: false)
    end

    it 'tells what the ads cost with an ad account, with the period before' do
      spend('101', 60, '12-10', impressions: 1000, clicks: 40)
      spend('101', 30, '12-11', impressions: 500, clicks: 10)
      spend('102', 10, '12-11')
      spend('101', 50, '11-10', impressions: 800, clicks: 20)
      2.times { click('101', '12-10 10:00') }
      click('101', '11-10 10:00')
      # An ad that is not of the ad account: a conversation, but not one of the cost.
      click('999', '12-12 10:00')

      result = ads

      expect(result.except(:daily)).to eq(
        conversations: pair(3, 1), connected: true, currency: 'BRL', currencies: ['BRL'], spend: pair(100.0, 50.0),
        impressions: pair(1500, 800), clicks: pair(50, 20), linked_conversations: pair(2, 1), cost_per_conversation: pair(50.0, 50.0)
      )
      expect(day(result[:daily], '2026-12-10')).to eq(conversations: 2, spend: 60.0)
      expect(day(result[:daily], '2026-12-11')).to eq(conversations: 0, spend: 40.0)
      expect(day(result[:daily], '2026-12-12')).to eq(conversations: 1, spend: 0)
    end

    it 'comes with an ad account even before the first number, and lists it among the connections' do
      ad_account
      create(:crm_ad_account, account: account, name: 'Conta B', sync_status: 'access_lost')
      create(:crm_ad_account, account: account, name: 'Desligada', enabled: false)

      result = overview

      expect(result[:ads]).to include(conversations: pair(0, 0), connected: true, spend: pair(0.0, 0.0), cost_per_conversation: pair(nil, nil))
      expect(result[:connections].map { |item| item.values_at(:kind, :name, :network, :state) })
        .to eq([['ads', 'Conta A', 'meta_ads', 'ok'], ['ads', 'Conta B', 'meta_ads', 'reconnect']])
      expect(result[:missing]).not_to include('ads')
    end

    it 'has no block when the module of the ads is off' do
      spend('101', 60, '12-10')
      click('101', '12-10 10:00')
      account.disable_features!('crm_ads')

      result = overview

      expect(result[:ads]).to be_nil
      expect(result[:connections]).to eq([])
    end
  end

  describe 'the connections' do
    it 'lists the inboxes of the networks by name, and whether each one asks to be connected again' do
      instagram.update!(name: 'Loja no Instagram')
      page.update!(name: 'Conversas da página')
      page.channel.prompt_reauthorization!
      create(:inbox, account: account)

      result = overview

      expect(result[:connections]).to eq(
        [{ kind: 'inbox', id: page.id, name: 'Facebook', label: 'Facebook (Loja Azul)', network: 'facebook', state: 'reconnect' },
         { kind: 'inbox', id: instagram.id, name: 'Loja no Instagram', label: 'Loja no Instagram (@minhaloja)', network: 'instagram',
           state: 'ok' }]
      )
      expect(result[:missing]).to eq(%w[ads])
    end

    it 'leaves out the Instagram of the old login, which has no comments nor posts' do
      create(:channel_instagram, account: account, instagram_id: 'ig-9')

      expect(overview).to include(connections: [], comments: nil, posts: nil)
    end

    it 'leaves out the network whose module is off' do
      instagram
      page
      account.disable_features!('channel_facebook')

      result = overview

      expect(result[:connections].pluck(:network)).to eq(%w[instagram])
      expect(result[:comments][:by_network].keys).to eq(%w[instagram])
      expect(result[:missing]).to eq(%w[ads])
    end
  end

  it 'asks the database the same number of times, whatever the amount of data' do
    fill = lambda do
      post = create(:instagram_post, inbox: instagram, posted_at: 2.days.ago, like_count: 3, comments_count: 2)
      create(:instagram_comment, instagram_post: post, commented_at: 1.day.ago)
      create(:google_business_review, google_business_profile: create(:google_business_profile, account: account), reviewed_at: 1.day.ago)
      create(:social_publication, account: account, status: 'scheduled', scheduled_at: 1.day.from_now, inboxes: [instagram])
    end
    count = lambda do
      queries = []
      ActiveSupport::Notifications.subscribed(->(*, query) { queries << query[:sql] unless query[:name] == 'SCHEMA' }, 'sql.active_record') do
        overview(inboxes: account.inboxes)
      end
      queries.size
    end
    create(:crm_ad_account, account: account)
    page
    fill.call
    # The first time also reads what stays in memory afterwards.
    count.call
    first = count.call

    3.times { fill.call }

    expect(count.call).to eq(first)
  end
end
