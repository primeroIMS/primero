import isEmpty from "lodash/isEmpty";

import { useMemoizedSelector } from "../../libs";
import { useI18n } from "../i18n";

import { selectUserModules } from "./selectors";
import { useApp } from "./use-app";

const ALLOWED_FILTER_KEYS = [
  "protection_concerns",
  "risk_level",
  "protection_risks",
  "self_harm_risk",
  "self_harm_thoughts",
  "record_owner",
  "current_location",
  "protection_status",
  "violence_type",
  "workflow",
  "referred_cases",
  "my_cases",
  "type_of_risk",
  "loc:owned_by_location2",
  "urgent_protection_concern",
  "marginalized_community_self_identifying",
  "displacement_status",
  "loc:incident_location"
];
const ALLOWED_LIST_HEADER_KEYS = [
  "priority",
  "name",
  "record_owner",
  "social_worker",
  "client_code",
  "current_location",
  "violence_type",
  "label",
  "date_of_incident",
  "registry_no"
];
const ALLOWED_DASHBOARD_KEYS = [
  "dashboard.protection_concerns",
  "dashboard.identified",
  "dashboard.case_risk",
  "dashboard.flagged_cases",
  "dashboard.action_needed.cases",
  "dashboard.case_overview",
  "dashboard.dash_group_overview",
  "dashboard.dash_cases_by_incident_type",
  "dashboard.workflow_team",
  "dashboard.cases_by_social_worker",
  "dashboard.reporting_locations",
  "dashboard.dash_case_incident_overview",
  "dashboard.with_incidents",
  "dashboard.with_new_incidents",
  "dashboard.without_incidents"
];
const ALLOWED_NAVIGATION_KEYS = ["navigation.cases", "navigation.registry_records", "navigation.incidents"];
const ALLOWED_ACTION_BUTTON_KEYS = [
  "case.skip_and_create",
  "forms.record_types.incident",
  "actions.incident_from_case",
  "incident.link_incident_to_case",
  "actions.incident_details_from_case"
];
const ALLOWED_PAGE_KEYS = [
  "cases.label",
  "case.create_new_case",
  "cases.register_new_case",
  "cases.show_case",
  "cases.selected_all_records",
  "cases.selected_records",
  "cases.selected_records_assign",
  "case.skip_and_create",
  "registry_records.label",
  "registry_records.register_new_registry_record",
  "registry_records.show_registry_record",
  "registry_records.selected_records",
  "registry_records.selected_all_records",
  "incidents.show_incident",
  "forms.record_types.incident",
  "incidents.label",
  "incidents.register_new_incident",
  "incidents.selected_records",
  "incidents.selected_all_records",
  "incidents.selected_records_assign",
  "incident.messages.creation_success",
  "incident.messages.update_success",
  "incident.link_incident_to_case_success",
  "incidents.disable_dialog_title",
  "incidents.disable_dialog",
  "incidents.disable_success",
  "incidents.enable_dialog_title",
  "incidents.enable_dialog",
  "incidents.enable_success",
  "reassign.incident_from_case_warning"
];
const ALLOWED_FORM_KEYS = ["incidents.type_violence", "forms.record_types.registry_details", "incidents.label"];

const FILTER = "filter";
const LIST_HEADER = "listHeader";
const DASHBOARD = "dashboard";
const NAVIGATION = "navigation";
const PAGE = "page";
const ACTION_BUTTON = "actionButton";
const FORMS = "form";

function selectCustomFilterKeys(userModules) {
  return userModules
    .valueSeq()
    .flatMap(userModule => userModule.getIn(["options", "custom_list_filters", "cases"], []))
    .map(filter => filter.field_name)
    .toArray();
}

function selectAllowedFeatureKeys(feature, customFilterKeys = []) {
  switch (feature) {
    case FILTER:
      return [...ALLOWED_FILTER_KEYS, ...customFilterKeys];
    case LIST_HEADER:
      return ALLOWED_LIST_HEADER_KEYS;
    case DASHBOARD:
      return ALLOWED_DASHBOARD_KEYS;
    case NAVIGATION:
      return ALLOWED_NAVIGATION_KEYS;
    case PAGE:
      return ALLOWED_PAGE_KEYS;
    case ACTION_BUTTON:
      return ALLOWED_ACTION_BUTTON_KEYS;
    case FORMS:
      return ALLOWED_FORM_KEYS;
    default:
      return [];
  }
}

function useSystemStrings(feature) {
  const i18n = useI18n();
  const { fieldLabels } = useApp();
  const userModules = useMemoizedSelector(state => selectUserModules(state));

  function interpolate(message, options) {
    return i18n.interpolate(message, options);
  }

  return {
    label: (key, fallbackI18nKey, options = {}) => {
      const fallback = options.noTranslateFallback ? fallbackI18nKey : i18n.t(fallbackI18nKey || key, options);

      if (feature) {
        const systemOrDefaultFieldLabel = fieldLabels.getIn(
          [key, i18n.locale],
          options.noTranslateFallback ? fallbackI18nKey : i18n.t(fallbackI18nKey || key, options)
        );
        const allowedKeys = selectAllowedFeatureKeys(feature, selectCustomFilterKeys(userModules));

        if (allowedKeys.includes(key)) {
          if (userModules.size === 1) {
            const message = userModules.first().getIn(["field_labels", key, i18n.locale], systemOrDefaultFieldLabel);

            if (!isEmpty(options)) {
              return interpolate(message, options);
            }

            return message;
          }

          if (!isEmpty(options)) {
            return interpolate(systemOrDefaultFieldLabel, options);
          }

          return systemOrDefaultFieldLabel;
        }

        return fallback;
      }

      return fallback;
    }
  };
}

export default useSystemStrings;

export { FILTER, LIST_HEADER, DASHBOARD, NAVIGATION, PAGE, ACTION_BUTTON, FORMS };
