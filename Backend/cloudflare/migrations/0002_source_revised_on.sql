ALTER TABLE timetable_revisions ADD COLUMN source_revised_on TEXT
    CHECK (source_revised_on IS NULL OR (
        length(source_revised_on) = 10
        AND substr(source_revised_on, 1, 4) != '0000'
        AND date(source_revised_on, '+0 days') IS source_revised_on
    ));
