<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import LgpdAPI from 'dashboard/api/lgpd';
import { useAccount } from 'dashboard/composables/useAccount';
import { formatDay } from './formatDate';

import NextButton from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import RequestDialog from './RequestDialog.vue';

// Requests of the data subject with the 15-day deadline (LGPD, Art. 19).
const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();

// Link to the contact while it still has its data (not anonymized, not deleted).
const contactRoute = request =>
  request.contact?.name && !request.contact.anonymized
    ? accountScopedRoute('contacts_edit', { contactId: request.contact.id })
    : null;

const isLoading = ref(true);
const loadFailed = ref(false);
const requests = ref([]);
const openCount = ref(0);
const overdueCount = ref(0);
const dialogRef = ref(null);

const load = async () => {
  isLoading.value = true;
  loadFailed.value = false;
  try {
    const { data } = await LgpdAPI.getRequests();
    requests.value = data.payload || [];
    openCount.value = data.open_count || 0;
    overdueCount.value = data.overdue_count || 0;
  } catch (_) {
    loadFailed.value = true;
  } finally {
    isLoading.value = false;
  }
};

const summary = computed(() => {
  if (!openCount.value) return t('LGPD.REQUESTS.NONE_OPEN');
  const open = t('LGPD.REQUESTS.OPEN_COUNT', openCount.value);
  if (!overdueCount.value) return open;
  return `${open} ${t('LGPD.REQUESTS.OVERDUE_COUNT', overdueCount.value)}`;
});

const deadline = request => {
  if (request.days_left === null || request.days_left === undefined) {
    return {
      text: t('LGPD.REQUESTS.CLOSED_ON', {
        date: formatDay(request.closed_at, locale.value),
      }),
      tone: 'text-n-slate-11',
    };
  }
  if (request.days_left < 0) {
    return {
      text: t('LGPD.REQUESTS.OVERDUE', -request.days_left),
      tone: 'text-n-ruby-11',
    };
  }
  return {
    text: t('LGPD.REQUESTS.DAYS_LEFT', request.days_left),
    tone: request.days_left <= 3 ? 'text-n-amber-11' : 'text-n-slate-11',
  };
};

onMounted(load);
</script>

<template>
  <section
    class="flex flex-col gap-4 rounded-xl p-4 outline outline-1 -outline-offset-1 outline-n-weak"
    data-testid="lgpd-requests"
  >
    <div class="flex flex-wrap items-start justify-between gap-3">
      <div class="flex min-w-[14rem] flex-1 flex-col gap-1">
        <h3 class="mb-0 text-heading-2 text-n-slate-12">
          {{ t('LGPD.REQUESTS.TITLE') }}
        </h3>
        <p class="mb-0 text-body-main text-n-slate-11">
          {{ t('LGPD.REQUESTS.DESCRIPTION') }}
        </p>
      </div>
      <NextButton
        data-testid="lgpd-request-new"
        :label="t('LGPD.REQUESTS.NEW')"
        icon="i-lucide-plus"
        sm
        @click="dialogRef?.open()"
      />
    </div>
    <div
      v-if="isLoading"
      class="flex items-center gap-2 text-body-main text-n-slate-11"
    >
      <Spinner />
      {{ t('LGPD.LOADING') }}
    </div>
    <div
      v-else-if="loadFailed"
      role="alert"
      class="flex flex-wrap items-center justify-between gap-3 rounded-xl bg-n-ruby-3 px-4 py-3 text-body-main text-n-ruby-11"
    >
      <span>{{ t('LGPD.LOAD_ERROR') }}</span>
      <NextButton :label="t('LGPD.RETRY')" slate faded sm @click="load" />
    </div>
    <template v-else>
      <p
        class="mb-0 text-body-main"
        :class="overdueCount ? 'text-n-ruby-11' : 'text-n-slate-12'"
        data-testid="lgpd-requests-summary"
      >
        {{ summary }}
      </p>
      <ul v-if="requests.length" class="m-0 flex flex-col gap-2 p-0">
        <li
          v-for="request in requests"
          :key="request.id"
          class="flex list-none flex-wrap items-start justify-between gap-2 rounded-lg bg-n-alpha-1 px-3 py-2"
          data-testid="lgpd-request-row"
        >
          <div class="flex min-w-0 flex-1 flex-col gap-0.5">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t(`LGPD.REQUESTS.KINDS.${request.kind.toUpperCase()}`) }}
              ·
              {{ t(`LGPD.REQUESTS.STATUSES.${request.status.toUpperCase()}`) }}
            </span>
            <span class="break-words text-xs text-n-slate-11">
              {{
                t('LGPD.REQUESTS.RECEIVED', {
                  date: formatDay(request.received_on, locale),
                  due: formatDay(request.due_on, locale),
                })
              }}
              <template v-if="request.contact">
                ·
                <router-link
                  v-if="contactRoute(request)"
                  :to="contactRoute(request)"
                  class="text-n-blue-11"
                  data-testid="lgpd-request-contact-link"
                >
                  {{ request.contact.name }}
                </router-link>
                <template v-else>
                  {{
                    request.contact.anonymized
                      ? t('LGPD.REQUESTS.CONTACT_ANONYMIZED', {
                          id: request.contact.id,
                        })
                      : t('LGPD.REQUESTS.CONTACT_MISSING', {
                          id: request.contact.id,
                        })
                  }}
                </template>
              </template>
            </span>
            <span
              class="text-xs"
              :class="deadline(request).tone"
              data-testid="lgpd-request-deadline"
            >
              {{ deadline(request).text }}
            </span>
            <span
              v-if="request.notes"
              class="break-words text-xs text-n-slate-11"
            >
              {{ request.notes }}
            </span>
          </div>
          <NextButton
            :label="t('LGPD.REQUESTS.EDIT')"
            slate
            ghost
            xs
            @click="dialogRef?.open(request)"
          />
        </li>
      </ul>
      <p v-else class="mb-0 text-body-main text-n-slate-11">
        {{ t('LGPD.REQUESTS.EMPTY') }}
      </p>
    </template>
    <RequestDialog ref="dialogRef" @saved="load" />
  </section>
</template>
