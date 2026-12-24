import orderBy from "lodash/orderBy";
import { parse } from "date-fns";

import { DATE_FORMAT, MONTH_AND_YEAR_FORMAT } from "../../../config";

import isDateRange from "./is-date-range";

export default (data, multiple = false) => {
  const monthYearFormatSpaced = MONTH_AND_YEAR_FORMAT.split("-").join(" - ");

  return orderBy(
    data,
    curr => {
      const value = multiple ? curr[0] : curr;
      const startDate = isDateRange(value) ? value.slice(0, 11) : value;
      const format = /^\d{2}-[A-Za-z]{3}-\d{4}$/.test(startDate) ? DATE_FORMAT : monthYearFormatSpaced;

      return parse(startDate, format, new Date()).getTime();
    },
    ["asc"]
  );
};
