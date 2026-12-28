# Seção "Anúncio" de "Ver detalhes da mensagem": o anúncio (ou publicação) que
# trouxe a mensagem, a partir do `referral` que a Meta, a Twilio, o WAHA ou o
# link rastreado do Google guardaram na mensagem.
#
# Só usa dados que já existem: o referral, o anúncio salvo em crm_ads (texto e
# miniatura guardados) e, para campanha e conjunto, a última linha de gasto já
# sincronizada (crm_ad_spends). Nunca chama a Meta nem o Google. Sem referral,
# devolve nil (o painel não mostra a seção). Valores de gasto não saem daqui.
class Messages::AdDetails
  MEDIA_TYPES = %w[image video].freeze

  def initialize(message)
    @message = message
    @referral = message.ad_referral || {}
  end

  def perform
    return if @referral.blank?

    {
      platform: platform, kind: kind, source_id: source_id, ctwa_clid: text('ctwa_clid'),
      headline: text('headline') || crm_ad&.headline.presence, body: text('body') || crm_ad&.body.presence,
      media_type: media_type, picture_url: picture_url, video_url: link(@referral['video_url']), source_url: source_url,
      **campaign
    }
  end

  private

  def text(key)
    value = @referral[key]
    value.to_s.strip.presence if value.is_a?(String) || value.is_a?(Integer)
  end

  def link(value)
    value if value.is_a?(String) && value.match?(%r{\Ahttps?://\S+\z}i)
  end

  def source_id
    text('source_id')
  end

  def source_url
    link(@referral['source_url']) || link(crm_ad&.source_url)
  end

  def crm_ad
    return @crm_ad if defined?(@crm_ad)

    @crm_ad = source_id && CrmAd.find_by(account_id: @message.account_id, source_id: source_id)
  end

  # 'instagram', 'facebook', 'google' ou nil quando o link não diz.
  def platform
    @referral['platform'].presence_in(%w[google instagram facebook]) || CrmAd.platform_for(@referral['source_url']) || crm_ad&.platform.presence
  end

  # 'ad' ou 'post'. Sem o tipo, só anúncio traz o id do clique (ctwa_clid).
  def kind
    type = text('source_type').to_s.downcase
    return type if %w[ad post].include?(type)

    text('ctwa_clid') ? 'ad' : 'post'
  end

  def media_type
    type = text('media_type').to_s.downcase
    return type if MEDIA_TYPES.include?(type)

    content_type = text('media_content_type').to_s.downcase
    return content_type.split('/').first if content_type.start_with?('image/', 'video/')

    crm_ad&.media_type.presence
  end

  # A cópia guardada pelo Chatwoot primeiro: os links da Meta expiram. Vídeo só
  # tem imagem na miniatura.
  def picture_url
    candidates = @referral.values_at('stored_thumbnail_url', 'image_url', 'thumbnail_url')
    candidates << @referral['media_url'] unless media_type == 'video'
    candidates << crm_ad&.picture_url
    candidates.filter_map { |url| link(url) if url.to_s.match?(%r{\Ahttps://}i) }.first
  end

  # Nome e id da campanha, do conjunto e do anúncio que a sincronização de
  # gastos já salvou; o id da campanha do link rastreado do Google também vale.
  def campaign
    place = catalog_place || {}
    {
      ad_name: place[:ad_name].presence,
      campaign_name: place[:campaign_name].presence,
      campaign_id: place[:external_campaign_id].presence || text('campaign_id') || crm_ad&.external_campaign_id.presence,
      adset_name: place[:adset_name].presence,
      adset_id: place[:external_adset_id].presence || text('ad_group_id')
    }
  end

  def catalog_place
    return if source_id.nil?

    crm_ads = crm_ad ? { source_id => crm_ad } : {}
    Crm::Ads::ReportCatalog.new(@message.account, [source_id], crm_ads).perform[source_id]
  end
end
