# frozen_string_literal: true

require 'rails_helper'

describe Reports::ReportFilterService do
  let(:fields) do
    {
      'registration_date' => Field.new(name: 'registration_date', type: Field::DATE_FIELD),
      'created_at' => Field.new(name: 'created_at', type: Field::DATE_FIELD, date_include_time: true),
      'status' => Field.new(name: 'status', type: Field::TEXT_FIELD)
    }
  end

  describe '.query_strings' do
    it 'combines inclusive date bounds while retaining other filters on the same field' do
      filters = [
        { 'attribute' => 'registration_date', 'constraint' => '>=', 'value' => '2023-12-31' },
        { 'attribute' => 'status', 'value' => 'open' },
        { 'attribute' => 'registration_date', 'constraint' => 'not_null' },
        { 'attribute' => 'registration_date', 'constraint' => '<=', 'value' => '2026-01-01' }
      ]

      expect(described_class.query_strings(filters, fields)).to eq(
        ['registration_date=2023-12-31..2026-01-01', 'status=open', 'registration_date=not_null']
      )
    end

    it 'uses the tightest bounds when a date field has multiple lower or upper bounds' do
      filters = [
        { 'attribute' => 'registration_date', 'constraint' => '>', 'value' => '2023-01-01' },
        { 'attribute' => 'registration_date', 'constraint' => '<', 'value' => '2026-01-01' },
        { 'attribute' => 'registration_date', 'constraint' => '>', 'value' => '2024-01-01' },
        { 'attribute' => 'registration_date', 'constraint' => '<', 'value' => '2025-01-01' }
      ]

      expect(described_class.query_strings(filters, fields)).to eq(['registration_date=2024-01-01..2025-01-01'])
    end

    it 'preserves times in datetime ranges' do
      filters = [
        { 'attribute' => 'created_at', 'constraint' => '>=', 'value' => '2024-01-01T08:30:00Z' },
        { 'attribute' => 'created_at', 'constraint' => '<=', 'value' => '2024-01-02T17:00:00Z' }
      ]

      expect(described_class.query_strings(filters, fields)).to eq(
        ['created_at=2024-01-01T08:30:00Z..2024-01-02T17:00:00Z']
      )
    end
  end
end
