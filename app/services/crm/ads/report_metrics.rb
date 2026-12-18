# Numbers of a group of ads (one ad, an ad set, a campaign or all of them) for
# Crm::Ads::Report, in one currency. People are counted once per group. Costs
# and return are nil when there is nothing to divide by.
class Crm::Ads::ReportMetrics
  def initialize(currency)
    @currency = currency
  end

  def of(rows)
    amount = rows.sum { |row| row[:spend] }
    conversations = rows.sum { |row| row[:conversations] }
    leads = rows.flat_map { |row| row[:leads] }.uniq.size
    sales = rows.flat_map { |row| row[:sales] }
    {
      spend: money(amount), impressions: rows.sum { |row| row[:impressions] }, clicks: rows.sum { |row| row[:clicks] },
      conversations: conversations, leads: leads, sales: sales.size, **value_of(sales),
      return: ratio(revenue(sales), amount), cost_per_conversation: ratio(amount, conversations),
      cost_per_lead: ratio(amount, leads), cost_per_sale: ratio(amount, sales.size)
    }
  end

  # Sold value; sales without value or in another currency are only counted.
  def value_of(sales)
    valued, without_value = sales.partition(&:value_cents)
    {
      revenue: money(revenue(sales)), sales_without_value: without_value.size,
      sales_other_currency: valued.count { |sale| sale.currency != @currency }
    }
  end

  def money(value)
    value.to_d.round(2).to_f
  end

  private

  def revenue(sales)
    sales.select { |sale| sale.currency == @currency }.sum { |sale| sale.value_cents.to_i } / 100.to_d
  end

  def ratio(value, divisor)
    divisor.zero? ? nil : money(value / divisor)
  end
end
