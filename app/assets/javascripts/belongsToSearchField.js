// The server searches users by email too, so the email has to be one of the fields matched here;
// otherwise Selectize hides the results of an email search.
const renderSearchResult = className => (item, escape) => {
  const email = item.email ? `<small>${escape(item.email)}</small>` : '';
  return `<div class="${className}"><span>${escape(item.dashboard_display_name)}</span>${email}</div>`;
};

const initializeBelongsToSearchFields = () => {
  document
    .querySelectorAll('select.js-belongs-to-search-field')
    .forEach(element => {
      if (element.selectize) return;

      const status = element.parentElement.querySelector(
        '[data-search-status]'
      );
      const showStatus = message => {
        if (status) status.textContent = message;
      };

      const $element = window.jQuery(element);
      $element.selectize({
        valueField: 'id',
        labelField: 'dashboard_display_name',
        searchField: ['dashboard_display_name', 'email'],
        placeholder: element.dataset.placeholder,
        create: false,
        preload: 'focus',
        render: {
          option: renderSearchResult('option'),
          item: renderSearchResult('item'),
        },
        onType: () => showStatus(''),
        onChange: () => showStatus(''),
        load(query, callback) {
          const isCurrent = () =>
            this.$control_input.val().trim() === query.trim();

          window.jQuery.ajax({
            url: `${element.dataset.url}?search=${encodeURIComponent(query.trim())}`,
            type: 'GET',
            dataType: 'json',
            error: () => {
              callback();
              if (isCurrent()) showStatus(element.dataset.errorMessage);
            },
            success: ({ resources }) => {
              callback(resources);
              if (!isCurrent()) return;
              const isEmpty = query.trim() && !resources.length;
              showStatus(
                isEmpty
                  ? element.dataset.emptyMessage.replace('%{query}', () =>
                      query.trim()
                    )
                  : ''
              );
            },
          });
        },
      });
    });
};

document.addEventListener('DOMContentLoaded', initializeBelongsToSearchFields);
document.addEventListener('turbo:load', initializeBelongsToSearchFields);
document.addEventListener('turbo:before-cache', () => {
  document
    .querySelectorAll('select.js-belongs-to-search-field')
    .forEach(element => {
      if (!element.selectize) return;

      // Selectize restores the original options when destroyed.
      const selectedOptions = Array.from(element.selectedOptions, option =>
        option.cloneNode(true)
      );
      element.selectize.destroy();
      element.replaceChildren(...selectedOptions);
    });
});
