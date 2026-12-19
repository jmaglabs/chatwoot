# National holidays of Brazil, calculated (no list to keep up to date): the fixed
# dates plus the ones that move with Easter (Carnival Monday and Tuesday, Good
# Friday and Corpus Christi). Black Consciousness Day (11/20) counts from 2024,
# when it became national. City and state holidays are not here.
module Crm::Holidays
  FIXED = { [1, 1] => 'Confraternização Universal', [4, 21] => 'Tiradentes', [5, 1] => 'Dia do Trabalho',
            [9, 7] => 'Independência do Brasil', [10, 12] => 'Nossa Senhora Aparecida', [11, 2] => 'Finados',
            [11, 15] => 'Proclamação da República', [12, 25] => 'Natal' }.freeze
  # Days from Easter Sunday.
  MOVABLE = { -48 => 'Carnaval', -47 => 'Carnaval', -2 => 'Sexta-feira Santa', 60 => 'Corpus Christi' }.freeze
  BLACK_CONSCIOUSNESS = [[11, 20], 'Dia da Consciência Negra', 2024].freeze

  module_function

  def holiday?(date)
    name(date).present?
  end

  # Name of the holiday on this date, or nil.
  def name(date)
    FIXED[[date.month, date.day]] || black_consciousness(date) || MOVABLE[(date - easter(date.year)).to_i]
  end

  def black_consciousness(date)
    (month_day, label, since) = BLACK_CONSCIOUSNESS
    label if month_day == [date.month, date.day] && date.year >= since
  end

  # Easter Sunday of the Gregorian calendar (anonymous algorithm).
  def easter(year)
    a = year % 19
    b, c = year.divmod(100)
    h = easter_h(a, b)
    i, k = c.divmod(4)
    l = (32 + (2 * (b % 4)) + (2 * i) - h - k) % 7
    easter_date(year, h + l - (7 * ((a + (11 * h) + (19 * l)) / 433)))
  end

  def easter_date(year, days)
    month = (days + 90) / 25
    Date.new(year, month, (days + (33 * month) + 19) % 32)
  end

  def easter_h(cycle, century)
    gap = ((8 * century) + 13) / 25
    ((19 * cycle) + century - (century / 4) - gap + 15) % 30
  end
end
