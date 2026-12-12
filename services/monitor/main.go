// Go Monitor package
package main

import (
	"context"
	"encoding/json"
	"log"
	"os"

	"github.com/gofiber/fiber/v2"
	"github.com/redis/go-redis/v9"
)

var ctx = context.Background()

const cErrorCode = 500

const (
	categoryActive   = "Active"
	categoryFinished = "Finished"
)

// CategorizeTask identifies if a task status is 'Active' or 'Finished'.
func CategorizeTask(status string) string {
	if status == "Completed" || status == "Archived" {
		return categoryFinished
	}

	return categoryActive
}

// TaskStatus extracts the "status" field from a task stored as JSON by the API.
// It returns an empty string if the JSON cannot be parsed.
func TaskStatus(taskJSON string) string {
	var task struct {
		Status string `json:"status"`
	}

	if err := json.Unmarshal([]byte(taskJSON), &task); err != nil {
		return ""
	}

	return task.Status
}

// CountTasks counts active and finished tasks from their JSON representations.
func CountTasks(tasksJSON []string) (active, finished int) {
	for _, taskJSON := range tasksJSON {
		if CategorizeTask(TaskStatus(taskJSON)) == categoryFinished {
			finished++
		} else {
			active++
		}
	}

	return active, finished
}

func main() {
	app := fiber.New()

	redisHost := os.Getenv("REDIS_HOST")
	if redisHost == "" {
		redisHost = "redis-db"
	}

	redisPort := os.Getenv("REDIS_PORT")
	if redisPort == "" {
		redisPort = "6379"
	}

	redisPassword := os.Getenv("REDIS_PASSWORD")

	redisAddr := redisHost + ":" + redisPort

	rdb := redis.NewClient(&redis.Options{
		Addr:     redisAddr,
		Password: redisPassword,
	})

	// Health check endpoint (Integration check)
	app.Get("/health", func(context *fiber.Ctx) error {
		err := rdb.Ping(ctx).Err()
		if err != nil {
			return context.Status(cErrorCode).JSON(fiber.Map{
				"status": "unhealthy",
				"error":  err.Error(),
			})
		}

		return context.JSON(fiber.Map{"status": "healthy", "service": "go-monitor"})
	})

	// Simple metrics endpoint
	app.Get("/metrics", func(context *fiber.Ctx) error {
		keys, _ := rdb.Keys(ctx, "task:*").Result()

		tasks := make([]string, 0, len(keys))

		for _, key := range keys {
			taskJSON, _ := rdb.Get(ctx, key).Result()
			tasks = append(tasks, taskJSON)
		}

		activeCount, finishedCount := CountTasks(tasks)

		return context.JSON(fiber.Map{
			"total":    len(keys),
			"active":   activeCount,
			"finished": finishedCount,
		})
	})

	// Start the server on port 8080
	log.Println("Server listening on port 8080...")
	log.Fatal(app.Listen(":8080"))
}
