require 'rails_helper'

RSpec.describe 'Google Business details API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:connection) { create(:google_business_connection, :connected, account: account) }
  let(:profile) { create(:google_business_profile, google_business_connection: connection, location_name: 'locations/2') }
  let(:address) { 'https://mybusinessbusinessinformation.googleapis.com/v1/locations/2' }
  let(:url) { "/api/v1/accounts/#{account.id}/google_business_profiles/#{profile.id}/details" }
  let(:location) do
    {
      name: 'locations/2', title: 'Loja Fictícia', phoneNumbers: { primaryPhone: '(11) 4002-0000', additionalPhones: ['(11) 4002-0001'] },
      websiteUri: 'https://example.com/', profile: { description: 'Uma loja de teste.' }, openInfo: { status: 'OPEN', canReopen: true },
      categories: { primaryCategory: { displayName: 'Loja de móveis' } },
      storefrontAddress: { addressLines: ['Rua de Teste, 1'], locality: 'Cidade', administrativeArea: 'SP' },
      regularHours: { periods: [
        { openDay: 'MONDAY', openTime: { hours: 9 }, closeDay: 'MONDAY', closeTime: { hours: 18, minutes: 30 } },
        { openDay: 'FRIDAY', openTime: { hours: 20 }, closeDay: 'SATURDAY', closeTime: { hours: 2 } },
        { openDay: 'SUNDAY', openTime: {}, closeDay: 'SUNDAY', closeTime: { hours: 24 } }
      ] },
      specialHours: { specialHourPeriods: [
        { startDate: { year: 2026, month: 12, day: 25 }, closed: true },
        { startDate: { year: 2027, month: 1, day: 6 }, openTime: { hours: 10 }, closeTime: { hours: 14 } },
        { startDate: { year: 2027, month: 1, day: 1 }, closed: true }
      ] },
      metadata: { hasVoiceOfMerchant: true, hasPendingEdits: true, mapsUri: 'https://maps.google.com/x', newReviewUri: 'javascript:alert(1)' }
    }
  end

  before do
    travel_to Time.utc(2026, 12, 30, 15)
    stub_request(:post, 'https://oauth2.googleapis.com/token').to_return_json(body: { access_token: 'token' })
    stub_request(:get, address).with(query: { readMask: GoogleBusiness::Client::INFO_FIELDS }).to_return_json(body: location)
  end

  def changes_told
    Audited::Audit.where(auditable: profile, action: 'update')
  end

  def show(user: admin)
    get url, headers: user.create_new_auth_token
    response.parsed_body
  end

  def send_changes(changes, version: show['version'])
    patch url, params: { version: version, changes: changes }, headers: admin.create_new_auth_token, as: :json
    response.parsed_body['code'] if response.body.present?
  end

  def on_google(**data)
    stub_request(:get, address).with(query: hash_including({})).to_return_json(body: location.merge(data))
  end

  def patched(mask, body)
    a_request(:patch, address).with(query: { updateMask: mask }) { |request| JSON.parse(request.body) == body.deep_stringify_keys }
  end

  it 'shows what is on Google now, with the special days still to come' do
    expect(show).to include(
      'title' => 'Loja Fictícia', 'phones' => ['(11) 4002-0000', '(11) 4002-0001'], 'website' => 'https://example.com/',
      'description' => 'Uma loja de teste.', 'status' => 'open', 'address' => 'Rua de Teste, 1, Cidade, SP', 'category' => 'Loja de móveis',
      'pending' => true, 'changed_by_google' => false, 'verified' => true, 'maps_url' => 'https://maps.google.com/x', 'review_url' => nil,
      'hours' => [{ 'day' => 'monday', 'opens' => '09:00', 'closes' => '18:30' }, { 'day' => 'friday', 'opens' => '20:00', 'closes' => '02:00' },
                  { 'day' => 'sunday', 'opens' => '00:00', 'closes' => '00:00' }],
      'hours_editable' => true,
      'special_hours' => [{ 'date' => '2027-01-01', 'closed' => true, 'opens' => nil, 'closes' => nil },
                          { 'date' => '2027-01-06', 'closed' => false, 'opens' => '10:00', 'closes' => '14:00' }]
    )
  end

  it 'sends only what changed, and tells it in the activity log' do
    stub_request(:patch, address).with(query: hash_including({})).to_return_json(body: {})
    expect { send_changes({ phones: ['(11) 4002-0002', ''], website: '', status: 'closed_temporarily' }) }.to change(changes_told, :count).by(1)

    expect(response).to have_http_status(:no_content)
    expect(patched('phoneNumbers,websiteUri,openInfo.status', phoneNumbers: { primaryPhone: '(11) 4002-0002', additionalPhones: [] },
                                                              openInfo: { status: 'CLOSED_TEMPORARILY' })).to have_been_made.once
    expect(Audited::Audit.last).to have_attributes(user: admin, auditable: profile, action: 'update')
    expect(Audited::Audit.last.audited_changes).to eq('record_name' => profile.title, 'fields' => %w[phones website status])
  end

  it 'writes the hours the way Google reads them' do
    stub_request(:patch, address).with(query: hash_including({})).to_return_json(body: {})
    send_changes({ hours: [{ day: 'saturday', opens: '22:00', closes: '03:00' }, { day: 'monday', opens: '00:00', closes: '00:00' }],
                   special_hours: [{ date: '2027-01-02', closed: true }, { date: '2027-01-01', opens: '09:00', closes: '00:00' }] })

    january = ->(day) { { year: 2027, month: 1, day: day } }
    expect(patched('regularHours,specialHours', {
                     regularHours: { periods: [
                       { openDay: 'SATURDAY', openTime: { hours: 22, minutes: 0 }, closeDay: 'SUNDAY', closeTime: { hours: 3, minutes: 0 } },
                       { openDay: 'MONDAY', openTime: { hours: 0, minutes: 0 }, closeDay: 'MONDAY', closeTime: { hours: 24 } }
                     ] },
                     specialHours: { specialHourPeriods: [
                       { startDate: january[1], openTime: { hours: 9, minutes: 0 }, endDate: january[1], closeTime: { hours: 24 } },
                       { startDate: january[2], closed: true }
                     ] }
                   })).to have_been_made.once
  end

  it 'sends nothing that Google would refuse' do
    monday = ->(opens, closes) { { day: 'monday', opens: opens, closes: closes } }
    day = ->(date, opens, closes) { { date: date, opens: opens, closes: closes } }
    {
      { title: ' ' } => 'name_blank', { phones: ['ligue já'] } => 'phone_invalid', { website: 'example.com' } => 'website_invalid',
      { description: 'a' * 751 } => 'description_long', { status: 'closed_permanently' } => 'profile_refused',
      { hours: [monday['09:00', '']] } => 'hours_invalid', { hours: [monday['09:00', '09:00']] } => 'hours_invalid',
      { hours: [monday['09:00', '12:00'], monday['11:00', '18:00']] } => 'hours_overlap',
      { hours: [{ day: 'sunday', opens: '22:00', closes: '05:00' }, monday['04:00', '12:00']] } => 'hours_overlap',
      { hours: [] } => 'special_without_hours',
      { special_hours: [day['2026-12-29', '09:00', '12:00']] } => 'special_past',
      { special_hours: [day['amanhã', '09:00', '12:00']] } => 'hours_invalid',
      { special_hours: [day['2027-01-01', '00:00', '00:00']] } => 'special_too_long',
      { special_hours: [day['2027-01-01', '20:00', '12:00']] } => 'special_too_long',
      { special_hours: [day['2027-01-01', '20:00', '03:00'], day['2027-01-02', '02:00', '12:00']] } => 'special_repeated',
      { special_hours: [day['2027-01-01', '20:00', '03:00'], { date: '2027-01-01', closed: true }] } => 'special_repeated'
    }.each { |changes, code| expect(send_changes(changes)).to eq(code) }
    expect(a_request(:patch, /mybusinessbusinessinformation/)).not_to have_been_made
  end

  it 'does not take a broken list of hours for an empty one, which would erase them' do
    [['x'], { day: 'monday', opens: '09:00', closes: '18:00' }, 'x'].each do |list|
      expect(send_changes({ hours: list })).to eq('hours_invalid')
      expect(send_changes({ special_hours: list })).to eq('hours_invalid')
    end
    expect(a_request(:patch, /mybusinessbusinessinformation/)).not_to have_been_made
  end

  it 'lets the hours that only Google can change as they are' do
    on_google(regularHours: { periods: [{ openDay: 'MONDAY', openTime: { hours: 9 }, closeDay: 'FRIDAY', closeTime: { hours: 18 } }] })
    expect(show['hours_editable']).to be(false)
    expect(send_changes({ hours: [{ day: 'monday', opens: '09:00', closes: '18:00' }] })).to eq('hours_on_google')
  end

  it 'does not write over what somebody changed on Google meanwhile' do
    version = show['version']
    on_google(title: 'Outro nome')
    expect(send_changes({ website: '' }, version: version)).to eq('profile_changed')
  end

  it 'tells a change that Google did not confirm, but not one it refused' do
    stub_request(:patch, address).with(query: hash_including({})).to_return_json(status: 400, body: { error: { status: 'INVALID_ARGUMENT' } })
    expect { expect(send_changes({ website: '' })).to eq('profile_refused') }.not_to change(changes_told, :count)

    stub_request(:patch, address).with(query: hash_including({})).to_timeout
    expect { expect(send_changes({ website: '' })).to eq('profile_unconfirmed') }.to change(changes_told, :count).by(1)
    expect(changes_told.last.audited_changes).to include('fields' => ['website'], 'confirmed' => false)
  end

  it 'is only for administrators' do
    show(user: create(:user, account: account, role: :agent))
    expect(response).to have_http_status(:unauthorized)
  end
end
