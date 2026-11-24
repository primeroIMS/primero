import orderBy from "lodash/orderBy";
import { parse } from "date-fns";

import { DATE_FORMAT } from "../../../config";

import isDateRange from "./is-date-range";

export default (data, multiple = false) => {
  return orderBy(
    data,
    curr => {
      const value = multiple ? curr[0] : curr;
      const startDate = isDateRange(value) ? value.slice(0, 11) : value;

      return parse(startDate, DATE_FORMAT, new Date()).getTime();
    },
    ["asc"]
  );
};
