package main

import "testing"

func TestCategorizeTask(t *testing.T) {
	if res := CategorizeTask("Completed"); res != "Finished" {
		t.Errorf("Expected Finished, got %s", res)
	}

	if res := CategorizeTask("Pending"); res != "Active" {
		t.Errorf("Expected Active, got %s", res)
	}

	if res := CategorizeTask("In Progress"); res != "Active" {
		t.Errorf("Expected Active, got %s", res)
	}
}

func TestTaskStatus(t *testing.T) {
	cases := map[string]string{
		`{"id":"1","title":"A","status":"Completed"}`: "Completed",
		`{"id":"2","title":"B","status":"Pending"}`:   "Pending",
		`{"id":"3","title":"C"}`:                      "",
		`not json`:                                    "",
	}

	for input, want := range cases {
		if got := TaskStatus(input); got != want {
			t.Errorf("TaskStatus(%q) = %q, want %q", input, got, want)
		}
	}
}

func TestCountTasks(t *testing.T) {
	tasks := []string{
		`{"id":"1","title":"A","status":"Pending"}`,
		`{"id":"2","title":"B","status":"Completed"}`,
		`{"id":"3","title":"C","status":"Completed"}`,
		`{"id":"4","title":"D","status":"Archived"}`,
		`broken`,
	}

	active, finished := CountTasks(tasks)
	if active != 2 || finished != 3 {
		t.Errorf("CountTasks() = (%d active, %d finished), want (2, 3)", active, finished)
	}
}
