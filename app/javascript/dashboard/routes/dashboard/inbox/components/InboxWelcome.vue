<script setup>
import { computed, onMounted, onUnmounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { useUISettings } from 'dashboard/composables/useUISettings';
import WeatherForecastAPI from 'dashboard/api/integrations/weatherForecast';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import {
  dayOfMonth,
  firstName,
  greetingPeriod,
  longDate,
  pickTimeZone,
  rainInfo,
  roundTemperature,
  symbolInfo,
  timeIn,
  weekdayLong,
  weekdayShort,
} from '../helpers/weatherForecast';

// Top of the Visão geral: a greeting for whoever opened it and, when the
// "Previsão do tempo" integration is on, today's weather and the next 7 days.
// The forecast comes from this server (MET Norway, with a cache); a failure
// shows a short message and never blocks the rest of the page.
const REFRESH_EVERY = 30 * 60 * 1000;
const CLOCK_EVERY = 60 * 1000;
const MET_URL = 'https://api.met.no/';
const LICENSE_URL = 'https://creativecommons.org/licenses/by/4.0/';

const { t, te, locale } = useI18n();
const currentUser = useMapGetter('getCurrentUser');
const { currentAccount } = useAccount();
const { uiSettings, updateUISettings } = useUISettings();

const forecast = ref(null);
const isLoading = ref(false);
const hasError = ref(false);
const now = ref(new Date());
let refreshTimer = null;
let clockTimer = null;
let controller = null;

const browserLocale = computed(() => String(locale.value).replace('_', '-'));
const isEnabled = computed(() => forecast.value?.enabled === true);
const collapsed = computed(
  () => uiSettings.value?.inbox_weather_collapsed === true
);

const timeZone = computed(() =>
  pickTimeZone(
    currentAccount.value?.reporting_timezone,
    forecast.value?.timezone
  )
);

const greeting = computed(() => {
  const period = greetingPeriod(now.value, timeZone.value);
  const name = firstName(currentUser.value);
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  if (!name) return t(`WEATHER.GREETING.${period}_ANONYMOUS`);
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return t(`WEATHER.GREETING.${period}`, { name });
});

const todayLabel = computed(() =>
  longDate(now.value, browserLocale.value, timeZone.value)
);

const conditionOf = code => {
  const { conditionKey } = symbolInfo(code);
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return te(conditionKey) ? t(conditionKey) : t('WEATHER.CONDITIONS.UNKNOWN');
};

const rainText = day => {
  const rain = rainInfo(day);
  if (!rain) return '';
  if (rain.kind === 'chance')
    return t('WEATHER.CARD.RAIN_CHANCE', { value: rain.value });
  if (rain.kind === 'none') return t('WEATHER.CARD.NO_RAIN');
  return t('WEATHER.CARD.RAIN_AMOUNT', {
    value: rain.value.toLocaleString(browserLocale.value),
  });
};

const today = computed(() => {
  const data = forecast.value;
  if (!data || data.error) return null;
  const symbol = data.current?.symbol || data.today?.symbol;
  const min = roundTemperature(data.today?.min);
  const max = roundTemperature(data.today?.max);
  return {
    ...symbolInfo(symbol),
    condition: conditionOf(symbol),
    temperature: roundTemperature(data.current?.temperature),
    minMax:
      min === null || max === null
        ? ''
        : t('WEATHER.CARD.MIN_MAX', { min, max }),
    rain: rainText(data.today),
  };
});

// The strip shows rain only from 1 mm (or any chance): less is noise there.
const dayRain = day => {
  const rain = rainInfo(day);
  if (!rain || rain.kind === 'none') return '';
  if (rain.kind === 'chance') {
    return rain.value > 0
      ? t('WEATHER.CARD.DAY_CHANCE', { value: rain.value })
      : '';
  }
  return rain.value >= 1
    ? t('WEATHER.CARD.DAY_RAIN', { value: Math.round(rain.value) })
    : '';
};

const days = computed(() =>
  (forecast.value?.days || []).map(day => {
    const min = roundTemperature(day.min);
    const max = roundTemperature(day.max);
    const condition = conditionOf(day.symbol);
    return {
      date: day.date,
      weekday: weekdayShort(day.date, browserLocale.value),
      dayNumber: dayOfMonth(day.date),
      min: min === null ? '–' : `${min}°`,
      max: max === null ? '–' : `${max}°`,
      rain: dayRain(day),
      ...symbolInfo(day.symbol),
      label: t('WEATHER.CARD.DAY_LABEL', {
        day: weekdayLong(day.date, browserLocale.value),
        condition,
        min: min ?? '–',
        max: max ?? '–',
      }),
      rainLabel: rainText(day),
    };
  })
);

const place = computed(() => {
  const city = forecast.value?.city;
  if (!city?.name) return '';
  return [city.name, city.region].filter(Boolean).join(', ');
});

const updatedAt = computed(() => {
  const value = forecast.value?.fetched_at;
  const time = value ? timeIn(value, browserLocale.value, timeZone.value) : '';
  return time ? t('WEATHER.CARD.UPDATED', { time }) : '';
});

const fetchForecast = async () => {
  controller?.abort();
  controller = new AbortController();
  isLoading.value = true;
  try {
    const { data } = await WeatherForecastAPI.forecast({
      signal: controller.signal,
    });
    forecast.value = data;
    hasError.value = false;
  } catch (error) {
    if (error?.name === 'CanceledError' || error?.code === 'ERR_CANCELED')
      return;
    const data = error?.response?.data;
    // 503 { enabled: true, error: 'unavailable' }: the card shows the message.
    if (data?.enabled) {
      forecast.value = { ...data, days: [] };
      hasError.value = true;
    } else if (!forecast.value) {
      // Without an answer (network, permission), only the greeting shows.
      forecast.value = { enabled: false };
    }
    // A failed refresh keeps the forecast already on screen.
  } finally {
    isLoading.value = false;
  }
};

const toggle = () => {
  updateUISettings({ inbox_weather_collapsed: !collapsed.value });
};

onMounted(() => {
  fetchForecast();
  refreshTimer = setInterval(fetchForecast, REFRESH_EVERY);
  clockTimer = setInterval(() => {
    now.value = new Date();
  }, CLOCK_EVERY);
});

onUnmounted(() => {
  clearInterval(refreshTimer);
  clearInterval(clockTimer);
  controller?.abort();
});
</script>

<template>
  <section class="flex flex-col px-1 pt-3 pb-1" data-inbox-welcome>
    <div class="flex items-start justify-between min-w-0 gap-2 px-1">
      <div class="flex flex-col min-w-0">
        <h2
          class="m-0 text-base font-semibold break-words text-n-slate-12"
          data-welcome-greeting
        >
          {{ greeting }}
        </h2>
        <p class="m-0 text-xs break-words text-n-slate-11">
          {{ todayLabel }}
        </p>
      </div>
      <div v-if="isEnabled" class="flex items-center flex-shrink-0 gap-1">
        <span
          v-if="collapsed && today && today.temperature !== null"
          class="flex items-center gap-1 text-sm font-medium tabular-nums text-n-slate-12"
          data-weather-compact
          :title="today.condition"
        >
          <Icon
            :icon="today.icon"
            class="flex-shrink-0 size-4"
            :class="today.color"
          />
          {{ $t('WEATHER.CARD.DEGREES', { value: today.temperature }) }}
        </span>
        <NextButton
          :icon="collapsed ? 'i-lucide-chevron-down' : 'i-lucide-chevron-up'"
          slate
          xs
          ghost
          data-weather-toggle
          :aria-expanded="!collapsed"
          :aria-label="
            collapsed ? $t('WEATHER.CARD.SHOW') : $t('WEATHER.CARD.HIDE')
          "
          :title="collapsed ? $t('WEATHER.CARD.SHOW') : $t('WEATHER.CARD.HIDE')"
          @click="toggle"
        />
      </div>
    </div>

    <div
      v-if="isEnabled && !collapsed"
      class="flex flex-col min-w-0 gap-3 p-3 mt-2 rounded-lg outline outline-1 outline-n-container bg-n-solid-2"
      data-weather-card
      :aria-label="$t('WEATHER.CARD.TITLE')"
      role="region"
    >
      <div
        v-if="hasError || !today"
        class="flex flex-wrap items-center gap-2 text-xs text-n-slate-11"
        data-weather-error
      >
        <Icon icon="i-lucide-cloud-off" class="flex-shrink-0 size-4" />
        <span class="break-words">{{ $t('WEATHER.CARD.UNAVAILABLE') }}</span>
        <button
          type="button"
          class="p-0 text-xs font-medium text-n-blue-11 hover:underline disabled:opacity-60"
          :disabled="isLoading"
          @click="fetchForecast"
        >
          {{ $t('WEATHER.CARD.RETRY') }}
        </button>
      </div>

      <template v-else>
        <div class="flex flex-wrap items-center gap-x-4 gap-y-2 min-w-0">
          <div class="flex items-center min-w-0 gap-3" data-weather-today>
            <Icon
              :icon="today.icon"
              class="flex-shrink-0 size-10"
              :class="today.color"
            />
            <span
              v-if="today.temperature !== null"
              class="text-3xl font-semibold leading-none tabular-nums text-n-slate-12"
              data-weather-now
            >
              {{ $t('WEATHER.CARD.DEGREES', { value: today.temperature }) }}
            </span>
            <div class="flex flex-col min-w-0">
              <span class="text-sm font-medium break-words text-n-slate-12">
                {{ today.condition }}
              </span>
              <span
                v-if="today.minMax"
                class="text-xs break-words tabular-nums text-n-slate-11"
              >
                {{ today.minMax }}
              </span>
              <span
                v-if="today.rain"
                class="text-xs break-words text-n-slate-11"
                data-weather-rain
              >
                {{ today.rain }}
              </span>
            </div>
          </div>
          <div
            v-if="place || updatedAt"
            class="flex flex-col min-w-0 text-xs ltr:sm:ml-auto rtl:sm:mr-auto sm:text-end text-n-slate-10"
          >
            <span v-if="place" class="break-words" data-weather-place>
              {{ place }}
            </span>
            <span v-if="updatedAt" class="break-words">{{ updatedAt }}</span>
          </div>
        </div>

        <div v-if="days.length" class="flex flex-col min-w-0 gap-1.5">
          <h3 class="m-0 text-xs font-medium text-n-slate-10">
            {{ $t('WEATHER.CARD.NEXT_DAYS') }}
          </h3>
          <ul
            class="grid grid-cols-7 gap-0.5 p-0 m-0 list-none sm:gap-1.5"
            data-weather-days
          >
            <li
              v-for="day in days"
              :key="day.date"
              class="flex flex-col items-center min-w-0 gap-0.5 px-0.5 py-1.5 rounded-md bg-n-alpha-1"
              :title="[day.label, day.rainLabel].filter(Boolean).join('. ')"
              :aria-label="
                [day.label, day.rainLabel].filter(Boolean).join('. ')
              "
              :data-weather-day="day.date"
            >
              <span
                class="text-xs font-medium leading-4 text-n-slate-12"
                aria-hidden="true"
              >
                {{ day.weekday }}
              </span>
              <span
                class="text-[0.6875rem] leading-3 text-n-slate-10 tabular-nums"
                aria-hidden="true"
              >
                {{ day.dayNumber }}
              </span>
              <Icon
                :icon="day.icon"
                class="flex-shrink-0 my-0.5 size-5"
                :class="day.color"
                aria-hidden="true"
              />
              <span
                class="text-xs font-semibold leading-4 tabular-nums text-n-slate-12"
                aria-hidden="true"
              >
                {{ day.max }}
              </span>
              <span
                class="text-xs leading-4 tabular-nums text-n-slate-10"
                aria-hidden="true"
              >
                {{ day.min }}
              </span>
              <span
                class="text-[0.6875rem] leading-3 tabular-nums text-n-blue-11 whitespace-nowrap min-h-3"
                aria-hidden="true"
              >
                {{ day.rain }}
              </span>
            </li>
          </ul>
        </div>

        <p class="m-0 text-[0.6875rem] break-words text-n-slate-10">
          {{ $t('WEATHER.CARD.ATTRIBUTION') }}
          <a
            :href="MET_URL"
            target="_blank"
            rel="noopener noreferrer"
            class="text-[0.6875rem] underline text-n-slate-11 hover:text-n-slate-12"
            >{{ $t('WEATHER.CARD.MET_NAME') }}</a
          >
          ·
          <a
            :href="LICENSE_URL"
            target="_blank"
            rel="noopener noreferrer"
            class="text-[0.6875rem] underline text-n-slate-11 hover:text-n-slate-12"
            >{{ $t('WEATHER.CARD.LICENSE') }}</a
          >
        </p>
      </template>
    </div>
  </section>
</template>
