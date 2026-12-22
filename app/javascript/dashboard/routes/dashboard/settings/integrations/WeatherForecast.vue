<script setup>
import { computed, onMounted, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useStore } from 'dashboard/composables/store';
import { useAlert } from 'dashboard/composables';
import WeatherForecastAPI from 'dashboard/api/integrations/weatherForecast';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import SettingsLayout from '../SettingsLayout.vue';
import BaseSettingsHeader from '../components/BaseSettingsHeader.vue';

// "Previsão do tempo": the admin turns the card of the Visão geral on or off
// and picks the city. The search runs on the server (OpenStreetMap), only on
// the button or Enter: its rules allow no search while typing.
const { t } = useI18n();
const store = useStore();

const loading = ref(true);
const loadError = ref(false);
const saving = ref(false);
const saveError = ref('');
const form = reactive({ enabled: false, city: null, timezone: '' });
const zones = ref([]);
const query = ref('');
const searching = ref(false);
const searchError = ref('');
const results = ref(null);

const SEARCH_ERRORS = {
  query_too_short: 'WEATHER.SETTINGS.QUERY_TOO_SHORT',
  busy: 'WEATHER.SETTINGS.BUSY',
  unavailable: 'WEATHER.SETTINGS.SEARCH_ERROR',
};

const cityFromSettings = city =>
  city
    ? {
        name: city.city_name,
        region: city.region,
        country: city.country,
        country_code: city.country_code,
        latitude: city.latitude,
        longitude: city.longitude,
        timezone: city.timezone,
      }
    : null;

const applySettings = data => {
  form.enabled = !!data.enabled;
  form.city = cityFromSettings(data.city);
  form.timezone = data.city?.timezone || '';
  zones.value = data.timezones || [];
};

const describe = city =>
  [city?.name, city?.region, city?.country].filter(Boolean).join(', ');

const cityLabel = computed(() => describe(form.city));

const zoneOptions = computed(() => {
  const list = [...new Set([...zones.value, form.timezone].filter(Boolean))];
  return list.map(zone => ({ value: zone, label: zone.replace(/_/g, ' ') }));
});

const isChosen = result =>
  !!form.city &&
  result.latitude === form.city.latitude &&
  result.longitude === form.city.longitude;

onMounted(async () => {
  try {
    const { data } = await WeatherForecastAPI.get();
    applySettings(data);
  } catch {
    loadError.value = true;
  } finally {
    loading.value = false;
  }
});

const search = async () => {
  searchError.value = '';
  const text = query.value.trim();
  if (text.length < 2) {
    searchError.value = t(SEARCH_ERRORS.query_too_short);
    return;
  }
  searching.value = true;
  try {
    const { data } = await WeatherForecastAPI.searchCities(text);
    results.value = data.payload || [];
  } catch (error) {
    const code = error?.response?.data?.error;
    searchError.value = t(SEARCH_ERRORS[code] || SEARCH_ERRORS.unavailable);
  } finally {
    searching.value = false;
  }
};

const choose = result => {
  form.city = { ...result };
  form.timezone = result.timezone || '';
  zones.value = result.timezones || [];
  saveError.value = '';
};

const save = async () => {
  saveError.value = '';
  if (form.enabled && !form.city) {
    saveError.value = t('WEATHER.SETTINGS.CITY_REQUIRED');
    return;
  }
  saving.value = true;
  try {
    const city = form.city ? { ...form.city, timezone: form.timezone } : null;
    const { data } = await WeatherForecastAPI.update({
      enabled: form.enabled,
      city,
    });
    applySettings(data);
    results.value = null;
    useAlert(t('WEATHER.SETTINGS.SAVED'));
    store.dispatch('integrations/get').catch(() => {});
  } catch (error) {
    const code = error?.response?.data?.error;
    saveError.value =
      code === 'city_required'
        ? t('WEATHER.SETTINGS.CITY_REQUIRED')
        : t('WEATHER.SETTINGS.SAVE_ERROR');
  } finally {
    saving.value = false;
  }
};
</script>

<template>
  <SettingsLayout :is-loading="loading">
    <template #header>
      <BaseSettingsHeader
        :title="t('WEATHER.SETTINGS.TITLE')"
        :description="t('WEATHER.SETTINGS.DESCRIPTION')"
        :back-button-label="t('INTEGRATION_SETTINGS.HEADER')"
      />
    </template>
    <template #body>
      <div
        class="flex flex-col gap-6 w-full min-w-0 text-n-slate-12"
        data-testid="weather-settings"
      >
        <p v-if="loadError" role="alert" class="m-0 text-n-ruby-11">
          {{ t('WEATHER.SETTINGS.LOAD_ERROR') }}
        </p>

        <template v-else>
          <section
            class="flex flex-col gap-4 p-4 sm:p-6 rounded-xl border border-n-weak bg-n-solid-1 min-w-0"
          >
            <h3 class="m-0 text-base font-medium">
              {{ t('WEATHER.SETTINGS.FORM_TITLE') }}
            </h3>
            <div class="flex items-start gap-3">
              <Switch
                v-model="form.enabled"
                class="mt-1"
                data-testid="weather-enabled"
              />
              <div class="flex flex-col min-w-0">
                <span class="text-sm font-medium break-words">
                  {{ t('WEATHER.SETTINGS.ENABLED') }}
                </span>
                <span class="text-sm text-n-slate-11 break-words">
                  {{ t('WEATHER.SETTINGS.ENABLED_HELP') }}
                </span>
              </div>
            </div>

            <div class="flex flex-col gap-1 min-w-0">
              <span class="text-sm font-medium">
                {{ t('WEATHER.SETTINGS.CITY') }}
              </span>
              <p
                class="m-0 text-sm break-words"
                :class="form.city ? 'text-n-slate-12' : 'text-n-slate-11'"
                data-testid="weather-city"
              >
                {{ cityLabel || t('WEATHER.SETTINGS.NO_CITY') }}
              </p>
            </div>

            <form
              class="flex flex-col gap-2 min-w-0"
              data-testid="weather-search"
              @submit.prevent="search"
            >
              <div class="flex flex-wrap items-end gap-2 min-w-0">
                <Input
                  v-model="query"
                  class="flex-1 min-w-[12rem]"
                  :label="t('WEATHER.SETTINGS.SEARCH_LABEL')"
                  :placeholder="t('WEATHER.SETTINGS.SEARCH_PLACEHOLDER')"
                  data-testid="weather-query"
                />
                <Button
                  type="submit"
                  icon="i-lucide-search"
                  :label="t('WEATHER.SETTINGS.SEARCH')"
                  :is-loading="searching"
                  :disabled="searching"
                  faded
                  data-testid="weather-search-button"
                />
              </div>
              <p class="m-0 text-xs text-n-slate-11 break-words">
                {{ t('WEATHER.SETTINGS.SEARCH_HINT') }}
              </p>
              <p
                v-if="searchError"
                role="alert"
                class="m-0 text-sm text-n-ruby-11 break-words"
                data-testid="weather-search-error"
              >
                {{ searchError }}
              </p>
            </form>

            <div v-if="results" class="flex flex-col gap-2 min-w-0">
              <p
                v-if="!results.length"
                class="m-0 text-sm text-n-slate-11 break-words"
                data-testid="weather-no-results"
              >
                {{ t('WEATHER.SETTINGS.NO_RESULTS') }}
              </p>
              <ul
                v-else
                class="flex flex-col gap-1 p-0 m-0 list-none"
                :aria-label="t('WEATHER.SETTINGS.RESULTS')"
                data-testid="weather-results"
              >
                <li
                  v-for="result in results"
                  :key="`${result.latitude},${result.longitude}`"
                  class="flex flex-wrap items-center justify-between gap-2 px-3 py-2 rounded-lg outline outline-1 outline-n-weak min-w-0"
                  :class="isChosen(result) ? 'bg-n-alpha-2' : ''"
                >
                  <span class="flex items-center gap-2 min-w-0 text-sm">
                    <span
                      class="i-lucide-map-pin flex-shrink-0 size-4 text-n-slate-11"
                    />
                    <span class="break-words min-w-0">{{
                      describe(result)
                    }}</span>
                  </span>
                  <Button
                    :label="
                      isChosen(result)
                        ? t('WEATHER.SETTINGS.CHOSEN')
                        : t('WEATHER.SETTINGS.CHOOSE')
                    "
                    :icon="isChosen(result) ? 'i-lucide-check' : ''"
                    :disabled="isChosen(result)"
                    xs
                    faded
                    slate
                    data-testid="weather-choose"
                    @click="choose(result)"
                  />
                </li>
              </ul>
            </div>

            <div v-if="form.city" class="flex flex-col gap-1 min-w-0">
              <label class="text-sm font-medium" for="weather-timezone">
                {{ t('WEATHER.SETTINGS.TIMEZONE') }}
              </label>
              <Select
                id="weather-timezone"
                v-model="form.timezone"
                class="max-w-full"
                :options="zoneOptions"
                data-testid="weather-timezone"
              />
              <p class="m-0 text-xs text-n-slate-11 break-words">
                {{ t('WEATHER.SETTINGS.TIMEZONE_HELP') }}
                {{ t('WEATHER.SETTINGS.UNIT') }}
              </p>
            </div>

            <p
              v-if="saveError"
              role="alert"
              class="m-0 text-sm text-n-ruby-11 break-words"
              data-testid="weather-save-error"
            >
              {{ saveError }}
            </p>
            <div>
              <Button
                :label="t('WEATHER.SETTINGS.SAVE')"
                :is-loading="saving"
                :disabled="saving"
                data-testid="weather-save"
                @click="save"
              />
            </div>
          </section>

          <section
            class="flex flex-col gap-2 p-4 sm:p-6 rounded-xl border border-n-weak bg-n-solid-1 min-w-0"
          >
            <h3 class="m-0 text-base font-medium">
              {{ t('WEATHER.SETTINGS.SOURCES') }}
            </h3>
            <p class="m-0 text-sm text-n-slate-11 break-words">
              {{ t('WEATHER.SETTINGS.SOURCE_MET') }}
              <a
                href="https://api.met.no/doc/TermsOfService"
                target="_blank"
                rel="noopener noreferrer"
                class="underline text-n-blue-11"
                >{{ t('WEATHER.SETTINGS.MET_LINK') }}</a
              >
            </p>
            <p class="m-0 text-sm text-n-slate-11 break-words">
              {{ t('WEATHER.SETTINGS.SOURCE_OSM') }}
              <a
                href="https://www.openstreetmap.org/copyright"
                target="_blank"
                rel="noopener noreferrer"
                class="underline text-n-blue-11"
                >{{ t('WEATHER.SETTINGS.OSM_LINK') }}</a
              >
            </p>
          </section>
        </template>
      </div>
    </template>
  </SettingsLayout>
</template>
