#[tokio::main]
async fn main() -> Result<(), model_router::AppError> {
    model_router::run(std::env::args().skip(1).collect()).await
}
