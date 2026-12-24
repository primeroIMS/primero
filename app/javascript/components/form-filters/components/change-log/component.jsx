import PropTypes from "prop-types";
import { fromJS } from "immutable";
import { useDispatch } from "react-redux";

import { useMemoizedSelector } from "../../../../libs";
import { useI18n } from "../../../i18n";
import { getRecordForms } from "../../../record-form";
import FiltersForm from "../filters-form";
// eslint-disable-next-line import/no-named-as-default
import useFormFilters from "../../use-form-filters";
import { fetchChangeLogs } from "../../../change-logs/action-creators";

import { FILTER_NAMES, NAME } from "./constants";
import { getFilters, onSubmitFn } from "./utils";

function Component({ selectedForm, formMode, primeroModule, recordId, recordType, showDrawer }) {
  const i18n = useI18n();
  const dispatch = useDispatch();
  const { setFormFilters, selectedFilters } = useFormFilters(selectedForm);

  const forms = useMemoizedSelector(state => getRecordForms(state, { recordType, primeroModule }));

  const filters = getFilters(forms, i18n);

  const handleSubmit = data => {
    const { formSelector, [FILTER_NAMES.form_unique_ids]: formNames, ...restData } = data;

    const formSelectorValue = {
      all: filters.at(0).options.map(option => option.id),
      all_with_meta: undefined,
      select_forms: formNames
    };

    const sanitizedData = {
      ...restData,
      [FILTER_NAMES.form_unique_ids]: formSelector ? formSelectorValue[formSelector] : formSelectorValue.all
    };

    onSubmitFn({ filters: sanitizedData, dispatch, fetchFn: fetchChangeLogs, setFormFilters, recordId, recordType });
  };

  const initialFilters = {
    formSelector: "all",
    [FILTER_NAMES.field_names]: (selectedFilters.get(FILTER_NAMES.field_names) || fromJS([])).reduce(
      (acc, elem) => [...acc, elem],
      []
    ),
    [FILTER_NAMES.form_unique_ids]: (selectedFilters.get(FILTER_NAMES.form_unique_ids) || fromJS([])).reduce(
      (acc, elem) => [...acc, elem],
      []
    )
  };

  return (
    !formMode.isNew && (
      <FiltersForm
        clearFields={[FILTER_NAMES.form_unique_ids, FILTER_NAMES.field_names]}
        defaultFilters={fromJS({ formSelector: "all" })}
        filters={filters}
        onSubmit={handleSubmit}
        initialFilters={initialFilters}
        showDrawer={showDrawer}
        closeDrawerOnSubmit
      />
    )
  );
}

Component.displayName = NAME;

Component.propTypes = {
  formMode: PropTypes.object,
  primeroModule: PropTypes.string,
  recordId: PropTypes.string,
  recordType: PropTypes.string,
  selectedForm: PropTypes.string,
  showDrawer: PropTypes.bool
};

export default Component;
