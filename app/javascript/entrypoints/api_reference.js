import { createApp } from 'vue';
import { createI18n } from 'vue-i18n';
import VueDOMPurifyHTML from 'vue-dompurify-html';
import App from '../apiReference/App.vue';
import ptBR from '../apiReference/i18n/pt_BR.json';
import { asMessageFunctions } from '../apiReference/helpers/messages';

// Public API reference (/api-reference), in Portuguese like its content.
const app = createApp(App, { config: window.apiReferenceConfig || {} });
app.use(
  createI18n({
    legacy: false,
    locale: 'pt_BR',
    messages: { pt_BR: asMessageFunctions(ptBR) },
  })
);
app.use(VueDOMPurifyHTML);

window.onload = () => {
  app.mount('#app');
};
