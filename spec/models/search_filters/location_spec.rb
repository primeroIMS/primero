# frozen_string_literal: true

require 'rails_helper'

describe SearchFilters::Location do
  before do
    clean_data(Child, Location)
  end

  after do
    clean_data(Child, Location)
  end

  %w[DL2 dl2 Dl2].each do |stored_code|
    context "with stored location code #{stored_code}" do
      let!(:location) { Location.create!(placename: 'District', location_code: stored_code) }
      let!(:record) { Child.create!(data: { location_current: stored_code }) }
      let!(:descendant_location) do
        Location.create!(
          placename: 'Town', location_code: "#{stored_code}01", hierarchy_path: "#{stored_code}.#{stored_code}01"
        )
      end
      let!(:descendant_record) { Child.create!(data: { location_current: descendant_location.location_code }) }
      let!(:other_record) { Child.create!(data: { location_current: 'OTHER' }) }

      %w[DL2 dl2 Dl2].each do |query_code|
        [SearchFilters::LocationList, SearchFilters::LocationValue].each do |filter_class|
          [nil, Child].each do |record_class|
            it "matches #{query_code} using #{filter_class} with #{record_class || 'JSON'} fields" do
              args = { field_name: 'loc:location_current' }
              args.merge!(
                filter_class == SearchFilters::LocationList ? { values: [query_code] } : { value: query_code }
              )
              filter = filter_class.new(args)

              expect(Child.where(filter.query(record_class)).pluck(:id)).to contain_exactly(
                record.id, descendant_record.id
              )
            end
          end
        end
      end
    end
  end
end
