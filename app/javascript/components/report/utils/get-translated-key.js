/* eslint-disable camelcase */

import { STRING_SOURCES_TYPES } from "../../../config";
import { hasApiDateFormat } from "../../../libs";

const isBooleanKey = key => ["true", "false"].includes(key);

export default (key, field, { agencies, i18n, locations, groupDatesBy } = {}) => {
  const incompleteDataLabel = i18n.t("report.incomplete_data");

  if (key === "incomplete_data" || key === incompleteDataLabel) {
    return incompleteDataLabel;
  }

  if (field?.option_strings_source === STRING_SOURCES_TYPES.AGENCY && agencies?.length > 0) {
    return agencies.find(agency => agency.id.toLowerCase() === key.toLowerCase())?.display_text;
  }

  if (field?.option_strings_source === STRING_SOURCES_TYPES.LOCATION && locations?.length > 0) {
    return locations.find(location => location.id === key.toUpperCase())?.display_text;
  }

  if (i18n && isBooleanKey(key)) {
    return i18n.t(key);
  }

  if (key.includes("..")) {
    const [start, end] = key.split("..");
    const startDate = start.split(" ")[0];
    const endDate = end.split(" ")[0];

    if (hasApiDateFormat(start)) {
      if (groupDatesBy === "year") {
        return i18n.localizeDate(startDate, "yyyy");
      }
      if (groupDatesBy === "month") {
        return i18n.localizeDate(startDate, "MMM - yyyy");
      }
      if (groupDatesBy === "week") {
        return `${i18n.localizeDate(startDate)} - ${i18n.localizeDate(endDate)}`;
      }
      if (groupDatesBy === "date") {
        return i18n.localizeDate(startDate);
      }
    } else {
      return key;
    }
  }

  return key;
};
