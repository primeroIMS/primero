import { useFormContext, useController } from "react-hook-form";
import Autocomplete from "@mui/material/Autocomplete";
import { TextField } from "@mui/material";
import PropTypes from "prop-types";

import { SelectFilter } from "../../../../../index-filters/components/filter-types";
import Panel from "../../../../../index-filters/components/panel";
import { useI18n } from "../../../../../i18n";

import { getOptions } from "./util";

const formSelectorName = "formSelector";

function Component(props) {
  const { filter, disabled, helpText } = props;
  const { field_name: fieldName } = filter;
  const formMethods = useFormContext();
  const i18n = useI18n();
  const { setValue, getValues } = formMethods;
  const { field } = useController({ name: formSelectorName, control: formMethods.control });
  const selectorOptions = getOptions(i18n);

  const handleReset = () => {
    setValue(formSelectorName, selectorOptions.at(0).id);
  };

  const handleChange = async (_event, newValue) => {
    await setValue(formSelectorName, newValue.id);

    if (newValue.id === "select_forms") {
      setValue(fieldName, []);
    }
  };

  const handleOptionSelected = (option, value) => {
    if (typeof value === "string") {
      return option.id === value;
    }

    return option.id === value.id;
  };

  const getFilterValue = () => {
    const values = getValues();

    return { [fieldName]: values[formSelectorName] || values[fieldName] };
  };

  const optionLabel = option => {
    let foundOption = option;

    if (typeof option === "string") {
      foundOption = selectorOptions.find(lookupValue =>
        [lookupValue?.code, lookupValue?.id, String(lookupValue?.id)].includes(option)
      );
    }

    if (!foundOption) {
      return option;
    }

    return foundOption.label;
  };

  return (
    <Panel filter={filter} getValues={getFilterValue} handleReset={handleReset} disabled={disabled} helpText={helpText}>
      <div>
        <Autocomplete
          disableListWrap
          onChange={handleChange}
          options={selectorOptions}
          value={field.value}
          isOptionEqualToValue={handleOptionSelected}
          getOptionLabel={optionLabel}
          renderInput={params => <TextField {...params} fullWidth margin="normal" variant="outlined" />}
          data-testid="select-filter"
        />
      </div>
      {field.value === "select_forms" && <SelectFilter {...props} noPanel />}
    </Panel>
  );
}

Component.displayName = "FormSectionFilter";

Component.propTypes = {
  addFilterToList: PropTypes.func,
  disabled: PropTypes.bool,
  filter: PropTypes.object.isRequired,
  helpText: PropTypes.string,
  mode: PropTypes.shape({
    defaultFilter: PropTypes.bool,
    secondary: PropTypes.bool
  }),
  moreSectionFilters: PropTypes.object,
  multiple: PropTypes.bool,
  noPanel: PropTypes.bool,
  reset: PropTypes.bool,
  setMoreSectionFilters: PropTypes.func,
  setReset: PropTypes.func
};

export default Component;
